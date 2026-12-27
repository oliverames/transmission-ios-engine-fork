// This file Copyright (C) 2013-2022 Mnemosyne LLC.
// It may be used under GPLv2 (SPDX: GPL-2.0-only), GPLv3 (SPDX: GPL-3.0-only),
// or any future license endorsed by Mnemosyne LLC.
// License text can be found in the licenses/ folder.

#include <algorithm>
#include <future>
#include <memory>
#include <string>
#include <string_view>
#include <utility>

#include <gtest/gtest.h>

#include <libtransmission/transmission.h>

#include <libtransmission/block-info.h>
#include <libtransmission/file-utils.h> // tr_file_read()
#include <libtransmission/file.h> // tr_sys_path_*()
#include <libtransmission/inout.h>
#include <libtransmission/quark.h>
#include <libtransmission/torrent-files.h>
#include <libtransmission/torrent.h>
#include <libtransmission/tr-strbuf.h>
#include <libtransmission/variant.h>

#include "test-fixtures.h"

using namespace std::literals;

namespace tr::test
{

auto constexpr MaxWaitMsec = 5000;

class IncompleteDirTest
    : public SessionTest
    , public ::testing::WithParamInterface<std::pair<std::string, std::string>>
{
protected:
    void SetUp() override
    {
        if (auto* map = settings()->get_if<tr_variant::Map>(); map != nullptr)
        {
            auto const download_dir = GetParam().second;
            map->insert_or_assign(TR_KEY_download_dir, download_dir);
            auto const incomplete_dir = GetParam().first;
            map->insert_or_assign(TR_KEY_incomplete_dir, incomplete_dir);
            map->insert_or_assign(TR_KEY_incomplete_dir_enabled, true);
        }

        SessionTest::SetUp();
    }

    static auto constexpr MaxWaitMsec = 3000;
};

TEST_P(IncompleteDirTest, incompleteDir)
{
    std::string const download_dir = tr_sessionGetDownloadDir(session_);
    std::string const incomplete_dir = tr_sessionGetIncompleteDir(session_);

    // init an incomplete torrent.
    // the test zero_torrent will be missing its first piece.
    tr_sessionSetIncompleteFileNamingEnabled(session_, true);
    auto* const tor = zeroTorrentInit(ZeroTorrentState::Partial);
    auto path = tr_pathbuf{};

    path.assign(incomplete_dir, '/', tr_torrentFile(tor, 0).name, tr_torrent_files::PartialFileSuffix);
    EXPECT_EQ(path, tr_torrentFindFile(tor, 0));
    path.assign(incomplete_dir, '/', tr_torrentFile(tor, 1).name);
    EXPECT_EQ(path, tr_torrentFindFile(tor, 1));
    EXPECT_EQ(tor->piece_size(), tr_torrentStat(tor).left_until_done);

    auto completeness = TR_LEECH;
    tr_sessionSetCompletenessCallback(
        session_,
        [&completeness](tr_torrent_id_t const /*tor_id*/, tr_completeness const c, bool const /*was_running*/) noexcept
        { completeness = c; });

    struct TestIncompleteDirData
    {
        tr_session* session = {};
        tr_torrent* tor = {};
        tr_block_index_t block = {};
        tr_piece_index_t pieceIndex = {};
        std::vector<uint8_t> buf;
        bool done = {};
    };

    auto const test_incomplete_dir_threadfunc = [](TestIncompleteDirData* data) noexcept
    {
        auto& tor = *data->tor;
        if (tr_ioWrite(tor, data->session->openFiles(), tor.block_loc(data->block), data->buf) == 0)
        {
            data->tor->on_block_received(data->block);
        }

        data->done = true;
    };

    // now finish writing it
    {
        auto data = TestIncompleteDirData{};
        data.session = session_;
        data.tor = tor;

        auto const [begin, end] = tor->block_span_for_piece(data.pieceIndex);

        for (tr_block_index_t block_index = begin; block_index < end; ++block_index)
        {
            data.buf.resize(tr_block_info::BlockSize);
            std::ranges::fill(data.buf, '\0');
            data.block = block_index;
            data.done = false;
            session_->run_in_session_thread(test_incomplete_dir_threadfunc, &data);

            auto const test = [&data]()
            {
                return data.done;
            };
            EXPECT_TRUE(waitFor(test, MaxWaitMsec));
        }
    }

    blockingTorrentVerify(tor);
    EXPECT_EQ(0, tr_torrentStat(tor).left_until_done);

    auto test = [&completeness]()
    {
        return completeness != TR_LEECH;
    };
    EXPECT_TRUE(waitFor(test, MaxWaitMsec));
    EXPECT_EQ(TR_SEED, completeness);

    auto const n = tr_torrentFileCount(tor);
    for (tr_file_index_t i = 0; i < n; ++i)
    {
        auto const expected = tr_pathbuf{ download_dir, '/', tr_torrentFile(tor, i).name };
        EXPECT_EQ(expected, tr_torrentFindFile(tor, i));
    }

    // cleanup
    tr_torrentRemove(tor, true);
}

INSTANTIATE_TEST_SUITE_P(
    IncompleteDir,
    IncompleteDirTest,
    ::testing::Values(
        // what happens when incompleteDir is a subdir of downloadDir
        std::make_pair(std::string{ "Downloads/Incomplete" }, std::string{ "Downloads" }),
        // test what happens when downloadDir is a subdir of incompleteDir
        std::make_pair(std::string{ "Downloads" }, std::string{ "Downloads/Complete" }),
        // test what happens when downloadDir and incompleteDir are siblings
        std::make_pair(std::string{ "Incomplete" }, std::string{ "Downloads" })));

/***
****
***/

using MoveTest = SessionTest;

TEST_F(MoveTest, setLocation)
{
    auto const target_dir = tr_pathbuf{ session_->configDir(), "/target"sv };
    tr_sys_dir_create(target_dir, TR_SYS_DIR_CREATE_PARENTS, 0777, nullptr);

    // init a torrent.
    auto* const tor = zeroTorrentInit(ZeroTorrentState::Complete);
    blockingTorrentVerify(tor);
    EXPECT_EQ(0, tr_torrentStat(tor).left_until_done);

    // now move it
    auto state = -1;
    tr_torrentSetLocation(tor, target_dir, true, &state);
    auto test = [&state]()
    {
        return state == TR_LOC_DONE;
    };
    EXPECT_TRUE(waitFor(test, MaxWaitMsec));
    EXPECT_EQ(TR_LOC_DONE, state);

    // confirm the torrent is still complete after being moved
    blockingTorrentVerify(tor);
    EXPECT_EQ(0, tr_torrentStat(tor).left_until_done);

    // confirm the files really got moved
    sync();
    auto const n = tr_torrentFileCount(tor);
    for (tr_file_index_t i = 0; i < n; ++i)
    {
        auto const expected = tr_pathbuf{ target_dir, '/', tr_torrentFile(tor, i).name };
        EXPECT_EQ(expected, tr_torrentFindFile(tor, i));
    }

    // cleanup
    tr_torrentRemove(tor, true);
}

class SetLocationTest : public MoveTest
{
protected:
    [[nodiscard]] static int setLocationAndWait(tr_torrent* tor, std::string_view const dir, bool const move)
    {
        auto volatile state = int{ TR_LOC_MOVING };
        tr_torrentSetLocation(tor, tr_pathbuf{ dir }, move, &state);
        EXPECT_TRUE(waitFor([&state]() { return state != TR_LOC_MOVING; }, MaxWaitMsec));
        return state;
    }

    static void expectAllFilesIn(tr_torrent const* tor, std::string_view const dir)
    {
        for (tr_file_index_t i = 0, n = tr_torrentFileCount(tor); i < n; ++i)
        {
            auto const expected = tr_pathbuf{ dir, '/', tr_torrentFile(tor, i).name };
            EXPECT_EQ(expected, tr_torrentFindFile(tor, i));
        }
    }

    static void expectContents(std::string_view const filename, std::string_view const expected)
    {
        auto contents = std::vector<char>{};
        EXPECT_TRUE(tr_file_read(filename, contents));
        EXPECT_EQ(expected, std::string_view(std::data(contents), std::size(contents)));
    }
};

TEST_F(SetLocationTest, refusesFolderWhereNameIsTaken)
{
    auto const target_dir = tr_pathbuf{ session_->configDir(), "/target"sv };
    auto* const tor = zeroTorrentInit(ZeroTorrentState::Complete);
    blockingTorrentVerify(tor);
    auto const old_dir = std::string{ tr_torrentGetDownloadDir(tor) };

    // the last file, so that a move that starts anyway is noticed
    auto const last = tr_torrentFileCount(tor) - 1U;
    for (auto const suffix : { ""sv, tr_torrent_files::PartialFileSuffix })
    {
        auto const taken = tr_pathbuf{ target_dir, '/', tr_torrentFile(tor, last).name, suffix };
        createFileWithContents(taken, "not ours"sv);

        EXPECT_EQ(TR_LOC_ERROR, setLocationAndWait(tor, target_dir, true));
        EXPECT_EQ(old_dir, tr_torrentGetDownloadDir(tor));
        expectAllFilesIn(tor, old_dir);
        expectContents(taken, "not ours"sv);
        EXPECT_FALSE(tr_sys_path_exists(tr_pathbuf{ target_dir, '/', tr_torrentFile(tor, 0).name }));

        EXPECT_TRUE(tr_sys_path_remove(taken));
    }

    // the folder it is already in
    EXPECT_EQ(TR_LOC_DONE, setLocationAndWait(tor, old_dir, true));
    expectAllFilesIn(tor, old_dir);

    // the names are free again
    EXPECT_EQ(TR_LOC_DONE, setLocationAndWait(tor, target_dir, true));
    expectAllFilesIn(tor, target_dir);

    tr_torrentRemove(tor, true);
}

TEST_F(SetLocationTest, refusesNameOfFileThatIsNotDownloadedYet)
{
    auto const target_dir = tr_pathbuf{ session_->configDir(), "/target"sv };
    auto* const tor = zeroTorrentInit(ZeroTorrentState::Complete);
    blockingTorrentVerify(tor);
    auto const old_dir = std::string{ tr_torrentGetDownloadDir(tor) };

    EXPECT_TRUE(tr_sys_path_remove(tr_pathbuf{ old_dir, '/', tr_torrentFile(tor, 0).name }));
    auto const taken = tr_pathbuf{ target_dir, '/', tr_torrentFile(tor, 0).name };
    createFileWithContents(taken, "not ours"sv);

    EXPECT_EQ(TR_LOC_ERROR, setLocationAndWait(tor, target_dir, true));
    EXPECT_EQ(old_dir, tr_torrentGetDownloadDir(tor));
    expectContents(taken, "not ours"sv);

    tr_torrentRemove(tor, true);
}

TEST_F(SetLocationTest, usesFilesThatAreAlreadyThereWithoutMoving)
{
    auto const target_dir = tr_pathbuf{ session_->configDir(), "/target"sv };
    auto* const tor = zeroTorrentInit(ZeroTorrentState::Complete);
    blockingTorrentVerify(tor);
    auto const old_dir = std::string{ tr_torrentGetDownloadDir(tor) };

    for (tr_file_index_t i = 0, n = tr_torrentFileCount(tor); i < n; ++i)
    {
        auto const file = tr_torrentFile(tor, i);
        createFileWithContents(tr_pathbuf{ target_dir, '/', file.name }, std::string(file.length, '\0'));
    }

    EXPECT_EQ(TR_LOC_DONE, setLocationAndWait(tor, target_dir, false));
    expectAllFilesIn(tor, target_dir);
    EXPECT_TRUE(tr_sys_path_exists(tr_pathbuf{ old_dir, '/', tr_torrentFile(tor, 0).name }));
    blockingTorrentVerify(tor);
    EXPECT_EQ(0, tr_torrentStat(tor).left_until_done);

    tr_torrentRemove(tor, true);
}

TEST_F(SetLocationTest, putsFilesBackWhenMoveFails)
{
    auto const target_dir = tr_pathbuf{ session_->configDir(), "/target"sv };
    auto* const tor = zeroTorrentInit(ZeroTorrentState::Complete);
    blockingTorrentVerify(tor);
    auto const old_dir = std::string{ tr_torrentGetDownloadDir(tor) };

    // a folder can't be moved as a file, so the move fails after the other files
    auto const last = tr_torrentFileCount(tor) - 1U;
    auto const blocker = tr_pathbuf{ old_dir, '/', tr_torrentFile(tor, last).name };
    EXPECT_TRUE(tr_sys_path_remove(blocker));
    EXPECT_TRUE(tr_sys_dir_create(blocker, 0, 0777));

    EXPECT_EQ(TR_LOC_ERROR, setLocationAndWait(tor, target_dir, true));
    EXPECT_EQ(old_dir, tr_torrentGetDownloadDir(tor));
    expectAllFilesIn(tor, old_dir);
    for (tr_file_index_t i = 0; i <= last; ++i)
    {
        EXPECT_FALSE(tr_sys_path_exists(tr_pathbuf{ target_dir, '/', tr_torrentFile(tor, i).name }));
    }

    // nothing of the failed move is in the way of the next one
    EXPECT_TRUE(tr_sys_path_remove(blocker));
    EXPECT_EQ(TR_LOC_DONE, setLocationAndWait(tor, target_dir, true));

    tr_torrentRemove(tor, true);
}

TEST_F(SetLocationTest, verifiesFilesInTheNewFolder)
{
    tr_sessionSetIncompleteFileNamingEnabled(session_, false); // it would rename the file
    auto const target_dir = tr_pathbuf{ session_->configDir(), "/target"sv };
    auto* const tor = zeroTorrentInit(ZeroTorrentState::Complete);
    blockingTorrentVerify(tor);
    ASSERT_EQ(0U, tr_torrentStat(tor).left_until_done);

    // the new folder has other data in one of the files
    auto const other = std::string(tr_torrentFile(tor, 0).length, 'x');
    auto const filename = tr_pathbuf{ target_dir, '/', tr_torrentFile(tor, 0).name };
    createFileWithContents(filename, other);

    EXPECT_EQ(TR_LOC_DONE, setLocationAndWait(tor, target_dir, false));
    auto const is_checked = [tor]()
    {
        auto const stat = tr_torrentStat(tor);
        return stat.activity == TR_STATUS_STOPPED && stat.left_until_done != 0U;
    };
    EXPECT_TRUE(waitFor(is_checked, MaxWaitMsec));
    EXPECT_EQ(tor->total_size(), tr_torrentStat(tor).left_until_done);
    expectContents(filename, other);

    tr_torrentRemove(tor, false);
}

TEST_F(SetLocationTest, verifiesBeforeStartingIfInterrupted)
{
    auto const target_dir = std::string{ session_->configDir() } + "/target";
    auto* tor = zeroTorrentInit(ZeroTorrentState::Complete);
    blockingTorrentVerify(tor);
    for (tr_file_index_t i = 0, n = tr_torrentFileCount(tor); i < n; ++i)
    {
        auto const file = tr_torrentFile(tor, i);
        createFileWithContents(tr_pathbuf{ target_dir, '/', file.name }, std::string(file.length, 'x'));
    }

    // In one go, so that the result of the check can't be used in between.
    auto const store_file = std::string{ tor->store_file() };
    auto const resume_file = std::string{ tor->resume_file() };
    auto store = std::vector<char>{};
    auto resume = std::vector<char>{};
    auto done = std::promise<void>{};
    session_->run_in_session_thread(
        [&]()
        {
            tor->set_location(target_dir, false, {});
            tr_torrentStop(tor);
            EXPECT_TRUE(tr_file_read(store_file, store));
            EXPECT_TRUE(tr_file_read(resume_file, resume));
            done.set_value();
        });
    done.get_future().wait();

    // load it again, as after a restart
    tr_torrentRemove(tor, false);
    ASSERT_TRUE(waitFor([this]() { return std::size(session_->torrents()) == 0U; }, MaxWaitMsec));
    createFileWithContents(store_file, std::data(store), std::size(store));
    createFileWithContents(resume_file, std::data(resume), std::size(resume));
    auto* const ctor = tr_ctorNew(session_);
    EXPECT_TRUE(ctor->set_metainfo_from_file(store_file));
    tr_ctorSetPaused(ctor, TR_FORCE, false);
    tor = createTorrentAndWaitForVerifyDone(ctor);
    tr_ctorFree(ctor);

    EXPECT_TRUE(waitFor([tor]() { return tr_torrentStat(tor).activity == TR_STATUS_DOWNLOAD; }, MaxWaitMsec));
    EXPECT_EQ(tor->total_size(), tr_torrentStat(tor).left_until_done);

    tr_torrentRemove(tor, true);
}

class SplitTorrentTest : public SetLocationTest
{
protected:
    void SetUp() override
    {
        auto* const map = settings()->get_if<tr_variant::Map>();
        map->insert_or_assign(TR_KEY_download_dir, "Downloads"sv);
        map->insert_or_assign(TR_KEY_incomplete_dir, "Incomplete"sv);
        map->insert_or_assign(TR_KEY_incomplete_dir_enabled, true);
        SetLocationTest::SetUp();
    }
};

// Without its first file, a torrent uses the incomplete dir for new files,
// and still uses its other files in the download dir.
TEST_F(SplitTorrentTest, finishesWhenItsOtherFilesAreInTheDownloadDir)
{
    auto const download_dir = std::string{ tr_sessionGetDownloadDir(session_) };
    auto const incomplete_dir = std::string{ tr_sessionGetIncompleteDir(session_) };
    auto* const tor = zeroTorrentInit(ZeroTorrentState::NoFiles);
    ASSERT_EQ(incomplete_dir, tr_torrentGetCurrentDir(tor));

    for (tr_file_index_t i = 0, n = tr_torrentFileCount(tor); i < n; ++i)
    {
        auto const file = tr_torrentFile(tor, i);
        auto const& dir = i == 0 ? incomplete_dir : download_dir;
        createFileWithContents(tr_pathbuf{ dir, '/', file.name }, std::string(file.length, '\0'));
    }

    blockingTorrentVerify(tor);
    EXPECT_TRUE(waitFor([tor, &download_dir]() { return tr_torrentGetCurrentDir(tor) == download_dir; }, MaxWaitMsec));
    EXPECT_EQ(0, tr_torrentStat(tor).left_until_done);
    EXPECT_EQ(tr_stat::Error::Ok, tr_torrentStat(tor).error);
    expectAllFilesIn(tor, download_dir);
    EXPECT_FALSE(tr_sys_path_exists(tr_pathbuf{ incomplete_dir, '/', tr_torrentFile(tor, 0).name }));

    tr_torrentRemove(tor, true);
}

TEST_F(SplitTorrentTest, movesFilesFromBothFolders)
{
    auto const download_dir = std::string{ tr_sessionGetDownloadDir(session_) };
    auto const incomplete_dir = std::string{ tr_sessionGetIncompleteDir(session_) };
    auto const target_dir = tr_pathbuf{ session_->configDir(), "/target"sv };
    auto* const tor = zeroTorrentInit(ZeroTorrentState::NoFiles);
    createFileWithContents(tr_pathbuf{ incomplete_dir, '/', tr_torrentFile(tor, 0).name }, "not finished"sv);
    createFileWithContents(tr_pathbuf{ download_dir, '/', tr_torrentFile(tor, 1).name }, std::string(4096U, '\0'));

    EXPECT_EQ(TR_LOC_DONE, setLocationAndWait(tor, target_dir, true));
    for (tr_file_index_t i = 0; i < 2; ++i)
    {
        auto const expected = tr_pathbuf{ target_dir, '/', tr_torrentFile(tor, i).name };
        EXPECT_EQ(expected, tr_torrentFindFile(tor, i));
    }

    tr_torrentRemove(tor, true);
}

} // namespace tr::test
