// This file Copyright (C) 2022 Mnemosyne LLC.
// It may be used under GPLv2 (SPDX: GPL-2.0-only), GPLv3 (SPDX: GPL-3.0-only),
// or any future license endorsed by Mnemosyne LLC.
// License text can be found in the licenses/ folder.

#include <array>
#include <cassert>
#include <cerrno>
#include <cstddef> // size_t
#include <cstdint> // uint64_t
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#ifndef _WIN32
#include <unistd.h> // symlink()
#endif

#include <gtest/gtest.h>

#include <libtransmission/transmission.h>

#include <libtransmission/error.h>
#include <libtransmission/file-utils.h>
#include <libtransmission/file.h>
#include <libtransmission/torrent-files.h>
#include <libtransmission/torrent-metainfo.h>
#include "libtransmission/tr-macros.h"
#include <libtransmission/tr-strbuf.h>

#include "test-fixtures.h"

using namespace std::literals;

class TorrentFilesTest : public ::tr::test::SandboxedTest
{
};

TEST_F(TorrentFilesTest, add)
{
    auto constexpr Path = "/hello/world"sv;
    auto constexpr Size = size_t{ 1024 };

    auto files = tr_torrent_files{};
    EXPECT_EQ(size_t{ 0U }, files.file_count());
    EXPECT_TRUE(std::empty(files));

    auto const file_index = files.add(Path, Size);
    EXPECT_EQ(tr_file_index_t{ 0U }, file_index);
    EXPECT_EQ(size_t{ 1U }, files.file_count());
    EXPECT_EQ(Size, files.file_size(file_index));
    EXPECT_EQ(Path, files.path(file_index));
    EXPECT_FALSE(std::empty(files));
}

TEST_F(TorrentFilesTest, setPath)
{
    auto constexpr Path1 = "/hello/world"sv;
    auto constexpr Path2 = "/hello/there"sv;
    auto constexpr Size = size_t{ 2048 };

    auto files = tr_torrent_files{};
    auto const file_index = files.add(Path1, Size);
    EXPECT_EQ(Path1, files.path(file_index));
    EXPECT_EQ(Size, files.file_size(file_index));

    files.set_path(file_index, Path2);
    EXPECT_EQ(Path2, files.path(file_index));
    EXPECT_EQ(Size, files.file_size(file_index));
}

TEST_F(TorrentFilesTest, clear)
{
    auto constexpr Path1 = "/hello/world"sv;
    auto constexpr Path2 = "/hello/there"sv;
    auto constexpr Size = size_t{ 2048 };

    auto files = tr_torrent_files{};
    files.add(Path1, Size);
    EXPECT_EQ(size_t{ 1U }, files.file_count());
    files.add(Path2, Size);
    EXPECT_EQ(size_t{ 2U }, files.file_count());

    files.clear();
    EXPECT_TRUE(std::empty(files));
    EXPECT_EQ(size_t{ 0U }, files.file_count());
}

TEST_F(TorrentFilesTest, sortedByPath)
{
    auto files = tr_torrent_files{};
    files.add("name/c"sv, 3U);
    files.add("name/a"sv, 1U);
    files.add("name/b"sv, 2U);

    auto const expected = std::vector<std::pair<std::string, uint64_t>>{ { "name/a", 1U }, { "name/b", 2U }, { "name/c", 3U } };
    EXPECT_EQ(expected, files.sorted_by_path());
}

TEST_F(TorrentFilesTest, find)
{
    static auto constexpr Contents = "hello"sv;
    auto const filename = tr_pathbuf{ sandboxDir(), "/first_dir/hello.txt"sv };
    createFileWithContents(std::string{ filename }, std::data(Contents), std::size(Contents));

    auto files = tr_torrent_files{};
    auto const file_index = files.add("first_dir/hello.txt", 1024);

    auto const search_path_1 = tr_pathbuf{ sandboxDir() };
    auto const search_path_2 = tr_pathbuf{ "/tmp"sv };

    auto search_path = std::vector<std::string_view>{ search_path_1.sv(), search_path_2.sv() };
    auto found = files.find(file_index, std::data(search_path), std::size(search_path));
    EXPECT_TRUE(found.has_value());
    assert(found.has_value());
    EXPECT_EQ(filename, found->filename());

    // same search, but with the search paths reversed
    search_path = std::vector<std::string_view>{ search_path_2.sv(), search_path_1.sv() };
    found = files.find(file_index, std::data(search_path), std::size(search_path));
    EXPECT_TRUE(found.has_value());
    assert(found.has_value());
    EXPECT_EQ(filename, found->filename());

    // now make it an incomplete file
    auto const partial_filename = tr_pathbuf{ filename, tr_torrent_files::PartialFileSuffix };
    EXPECT_TRUE(tr_sys_path_rename(filename, partial_filename));
    search_path = std::vector<std::string_view>{ search_path_1.sv(), search_path_2.sv() };
    found = files.find(file_index, std::data(search_path), std::size(search_path));
    EXPECT_TRUE(found.has_value());
    assert(found.has_value());
    EXPECT_EQ(partial_filename, found->filename());

    // same search, but with the search paths reversed
    search_path = std::vector<std::string_view>{ search_path_2.sv(), search_path_1.sv() };
    found = files.find(file_index, std::data(search_path), std::size(search_path));
    EXPECT_TRUE(found.has_value());
    assert(found.has_value());
    EXPECT_EQ(partial_filename, found->filename());

    // what about if we look for a file that does not exist
    EXPECT_TRUE(tr_sys_path_remove(partial_filename));
    EXPECT_FALSE(files.find(file_index, std::data(search_path), std::size(search_path)));
}

TEST_F(TorrentFilesTest, moveKeepsFilesInTheNewFolder)
{
    auto const old_dir = tr_pathbuf{ sandboxDir(), "/old"sv };
    auto const new_dir = tr_pathbuf{ sandboxDir(), "/new"sv };
    auto files = tr_torrent_files{};
    files.add("a", 1);
    files.add("b", 1);
    createFileWithContents(tr_pathbuf{ old_dir, "/a"sv }, "1"sv);
    createFileWithContents(tr_pathbuf{ new_dir, "/b"sv }, "2"sv);

    // "b" could be anyone's
    auto const only_old = std::array{ old_dir.sv() };
    auto error = tr_error{};
    EXPECT_FALSE(files.move(only_old, new_dir, "", &error));
    EXPECT_EQ(EEXIST, error.code());
    EXPECT_TRUE(tr_sys_path_exists(tr_pathbuf{ old_dir, "/a"sv }));
    EXPECT_FALSE(tr_sys_path_exists(tr_pathbuf{ new_dir, "/a"sv }));

    // "a" is in both folders, so one of them isn't the torrent's
    createFileWithContents(tr_pathbuf{ new_dir, "/a"sv }, "3"sv);
    auto const both = std::array{ old_dir.sv(), new_dir.sv() };
    EXPECT_FALSE(files.move(both, new_dir));
    EXPECT_FALSE(files.move(both, tr_pathbuf{ sandboxDir(), "/third"sv }));
    auto contents = std::vector<char>{};
    EXPECT_TRUE(tr_file_read(tr_pathbuf{ new_dir, "/a"sv }, contents));
    EXPECT_EQ("3"sv, std::string_view(std::data(contents), std::size(contents)));
    EXPECT_TRUE(tr_sys_path_remove(tr_pathbuf{ new_dir, "/a"sv }));

    // "b" is the torrent's own
    EXPECT_TRUE(files.move(both, new_dir));
    EXPECT_TRUE(tr_sys_path_exists(tr_pathbuf{ new_dir, "/a"sv }));
    EXPECT_TRUE(tr_sys_path_exists(tr_pathbuf{ new_dir, "/b"sv }));
}

TEST_F(TorrentFilesTest, moveCollectsFilesFromAllOldFolders)
{
    auto const dirs = std::array{ tr_pathbuf{ sandboxDir(), "/one"sv }, tr_pathbuf{ sandboxDir(), "/two"sv } };
    auto const old_dirs = std::array{ dirs[0].sv(), dirs[1].sv() };
    auto const new_dir = tr_pathbuf{ sandboxDir(), "/new"sv };
    auto files = tr_torrent_files{};
    files.add("t/a", 1);
    files.add("t/b", 1);
    createFileWithContents(tr_pathbuf{ dirs[0], "/t/a"sv }, "1"sv);
    createFileWithContents(tr_pathbuf{ dirs[1], "/t/b.part"sv }, "2"sv);

    EXPECT_TRUE(files.move(old_dirs, new_dir, "t"));
    EXPECT_TRUE(tr_sys_path_exists(tr_pathbuf{ new_dir, "/t/a"sv }));
    EXPECT_TRUE(tr_sys_path_exists(tr_pathbuf{ new_dir, "/t/b.part"sv }));
    EXPECT_FALSE(tr_sys_path_exists(tr_pathbuf{ dirs[0], "/t"sv }));
    EXPECT_FALSE(tr_sys_path_exists(tr_pathbuf{ dirs[1], "/t"sv }));
}

// Has to hold whether or not the volume tells the names apart.
TEST_F(TorrentFilesTest, moveHandlesNamesThatDifferOnlyInCase)
{
    auto const old_dir = tr_pathbuf{ sandboxDir(), "/old"sv };
    auto files = tr_torrent_files{};
    files.add("t/A", 1);
    files.add("t/a", 1);
    createFileWithContents(tr_pathbuf{ old_dir, "/t/A"sv }, "1"sv);
    createFileWithContents(tr_pathbuf{ old_dir, "/t/a"sv }, "1"sv);

    // to another folder, and then to the same name in capitals
    auto const new_dir = tr_pathbuf{ sandboxDir(), "/new"sv };
    auto const new_dir_in_capitals = tr_pathbuf{ sandboxDir(), "/NEW"sv };
    EXPECT_TRUE(files.move(std::array{ old_dir.sv() }, new_dir, "t"));
    EXPECT_TRUE(files.move(std::array{ new_dir.sv() }, new_dir_in_capitals, "t"));
    for (auto const name : { "/t/A"sv, "/t/a"sv })
    {
        EXPECT_FALSE(tr_sys_path_exists(tr_pathbuf{ old_dir, name }));
        EXPECT_TRUE(tr_sys_path_exists(tr_pathbuf{ new_dir_in_capitals, name }));
    }
}

#ifndef _WIN32
TEST_F(TorrentFilesTest, moveKeepsFilesThatTheNewFolderLinksTo)
{
    auto const old_dir = tr_pathbuf{ sandboxDir(), "/old"sv };
    auto const new_dir = tr_pathbuf{ sandboxDir(), "/new"sv };
    auto files = tr_torrent_files{};
    files.add("t/a", 1);
    auto const filename = tr_pathbuf{ old_dir, "/t/a"sv };
    createFileWithContents(filename, "1"sv);
    EXPECT_TRUE(tr_sys_dir_create(new_dir, 0, 0777));
    EXPECT_EQ(0, symlink(tr_pathbuf{ old_dir, "/t"sv }.c_str(), tr_pathbuf{ new_dir, "/t"sv }.c_str()));

    EXPECT_TRUE(files.move(std::array{ old_dir.sv() }, new_dir, "t"));
    EXPECT_TRUE(tr_sys_path_exists(filename));
}
#endif

TEST_F(TorrentFilesTest, hasAnyLocalData)
{
    static auto constexpr Contents = "hello"sv;
    auto const filename = tr_pathbuf{ sandboxDir(), "/first_dir/hello.txt"sv };
    createFileWithContents(std::string{ filename }, std::data(Contents), std::size(Contents));

    auto files = tr_torrent_files{};
    files.add("first_dir/hello.txt", 1024);

    auto const search_path_1 = tr_pathbuf{ sandboxDir() };
    auto const search_path_2 = tr_pathbuf{ "/tmp"sv };

    auto search_path = std::vector<std::string_view>{ search_path_1.sv(), search_path_2.sv() };
    EXPECT_TRUE(files.has_any_local_data(std::data(search_path), 2U));
    EXPECT_TRUE(files.has_any_local_data(std::data(search_path), 1U));
    EXPECT_FALSE(files.has_any_local_data(std::data(search_path) + 1, 1U));
    EXPECT_FALSE(files.has_any_local_data(std::data(search_path), 0U));
}

TEST_F(TorrentFilesTest, mimeType)
{
    auto const filename = tr_pathbuf{ LIBTRANSMISSION_TEST_ASSETS_DIR, "/alice_in_wonderland_librivox_archive.torrent"sv };
    auto metainfo = tr_torrent_metainfo{};
    EXPECT_TRUE(metainfo.parse_torrent_file(filename));
    EXPECT_EQ("audio/mpeg"sv, metainfo.files().primary_mime_type());
}

TEST_F(TorrentFilesTest, mimeTypeVideoMp4)
{
    auto files = tr_torrent_files{};
    files.add("name/name.mp4"sv, 4'500'000'000U);
    files.add("name/name.info"sv, 2048U);
    files.add("name/SHA512sum"sv, 139U);
    EXPECT_EQ("video/mp4"sv, files.primary_mime_type());
}

TEST_F(TorrentFilesTest, isSubpathPortable)
{
    static auto constexpr NotWin32 = TR_IF_WIN32(false, true);

    static auto constexpr Tests = std::array<std::pair<std::string_view, bool>, 18>{ {
        // never portable
        { ".", false },
        { "..", false },

        // don't end with periods
        { "foo.", NotWin32 },
        { "foo..", NotWin32 },

        // don't begin or end with whitespace
        { " foo ", NotWin32 },
        { " foo", NotWin32 },
        { "foo ", NotWin32 },

        // reserved names
        { "COM1", NotWin32 },
        { "COM1.txt", NotWin32 },
        { "Com1", NotWin32 },
        { "com1", NotWin32 },

        // reserved characters
        { "hell:o.txt", NotWin32 },
        { "hell\to.txt", false },

        // everything else
        { ".foo", true },
        { "com99.txt", true },
        { "foo", true },
        { "hello.txt", true },
        { "hello#.txt", true },
    } };

    for (auto const& [subpath, expected] : Tests)
    {
        EXPECT_EQ(expected, tr_torrent_files::is_subpath_sanitized(subpath)) << " subpath " << subpath;
    }
}
