// This file Copyright © Mnemosyne LLC.
// It may be used under GPLv2 (SPDX: GPL-2.0-only), GPLv3 (SPDX: GPL-3.0-only),
// or any future license endorsed by Mnemosyne LLC.
// License text can be found in the licenses/ folder.

#include <algorithm> // std::find()
#include <array>
#include <cerrno>
#include <cstddef>
#include <cctype>
#include <functional>
#include <iterator>
#include <optional>
#include <ranges>
#include <set>
#include <span>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include <fmt/format.h>

#include <small/map.hpp>

#include "libtransmission/error.h"
#include "libtransmission/file-utils.h"
#include "libtransmission/file.h"
#include "libtransmission/log.h"
#include "libtransmission/string-utils.h"
#include "libtransmission/torrent-files.h"
#include "libtransmission/tr-strbuf.h"
#include "libtransmission/types.h"
#include "libtransmission/utils.h"

using namespace std::literals;

namespace
{

using file_func_t = std::function<void(std::string_view filename)>;

[[nodiscard]] bool is_folder(std::string_view const path)
{
    auto const info = tr_sys_path_get_info(path);
    return info && info->isFolder();
}

[[nodiscard]] bool is_empty_folder(std::string_view const path)
{
    if (!is_folder(path))
    {
        return false;
    }

    if (auto const odir = tr_sys_dir_open(path); odir != TR_BAD_SYS_DIR)
    {
        char const* name_cstr = nullptr;
        while ((name_cstr = tr_sys_dir_read_name(odir)) != nullptr)
        {
            auto const name = std::string_view{ name_cstr };
            if (name != "." && name != "..")
            {
                tr_sys_dir_close(odir);
                return false;
            }
        }
        tr_sys_dir_close(odir);
    }

    return true;
}

void depth_first_walk(std::string_view const path, file_func_t const& func, std::optional<int> max_depth = {})
{
    if (is_folder(path) && (!max_depth || *max_depth > 0))
    {
        if (auto const odir = tr_sys_dir_open(path); odir != TR_BAD_SYS_DIR)
        {
            char const* name_cstr = nullptr;
            while ((name_cstr = tr_sys_dir_read_name(odir)) != nullptr)
            {
                auto const name = std::string_view{ name_cstr };
                if (name == "." || name == "..")
                {
                    continue;
                }

                depth_first_walk(tr_pathbuf{ path, '/', name }, func, max_depth ? *max_depth - 1 : max_depth);
            }

            tr_sys_dir_close(odir);
        }
    }

    func(path);
}

bool is_junk_file(std::string_view filename)
{
    auto const base = tr_sys_path_basename(filename);

#ifdef __APPLE__
    // check for resource forks. <http://web.archive.org/web/20101010051608/http://support.apple.com/kb/TA20578>
    if (tr_strv_starts_with(base, "._"sv))
    {
        return true;
    }
#endif

    auto constexpr Files = std::array<std::string_view, 3>{
        ".DS_Store"sv,
        "Thumbs.db"sv,
        "desktop.ini"sv,
    };

    return std::ranges::find(Files, base) != std::ranges::end(Files);
}

bool set_taken_error(std::string_view const path, tr_error* const error)
{
    error->set_from_errno(EEXIST);
    error->prefix_message(fmt::format("'{:s}': ", path));
    return false;
}

bool move_without_replacing(std::string_view const old_path, std::string_view const path, tr_error* const error)
{
    return tr_sys_path_exists(path) ? set_taken_error(path, error) : tr_file_move(old_path, path, true, error);
}

} // unnamed namespace

// ---

std::optional<tr_torrent_files::FoundFile> tr_torrent_files::find(
    tr_file_index_t file_index,
    std::string_view const* paths,
    size_t n_paths) const
{
    auto filename = tr_pathbuf{};
    auto const& subpath = path(file_index);

    for (size_t path_idx = 0; path_idx < n_paths; ++path_idx)
    {
        auto const base = paths[path_idx];

        filename.assign(base, '/', subpath);
        if (auto const info = tr_sys_path_get_info(filename); info)
        {
            return FoundFile{ *info, std::move(filename), std::size(base) };
        }

        filename.assign(base, '/', subpath, PartialFileSuffix);
        if (auto const info = tr_sys_path_get_info(filename); info)
        {
            return FoundFile{ *info, std::move(filename), std::size(base) };
        }
    }

    return {};
}

bool tr_torrent_files::has_any_local_data(std::string_view const* paths, size_t n_paths) const
{
    for (tr_file_index_t i = 0, n = file_count(); i < n; ++i)
    {
        if (find(i, paths, n_paths))
        {
            return true;
        }
    }

    return false;
}

std::string_view tr_torrent_files::primary_mime_type() const
{
    // count up how many bytes there are for each mime-type in the torrent
    auto size_per_mime_type = small::unordered_map<std::string_view, size_t, 256U>{};
    for (tr_file_index_t i = 0, n = file_count(); i < n; ++i)
    {
        auto const mime_type = tr_get_mime_type_for_filename(path(i));
        size_per_mime_type[mime_type] += file_size(i);
    }

    if (std::empty(size_per_mime_type))
    {
        // https://developer.mozilla.org/en-US/docs/Web/HTTP/Basics_of_HTTP/MIME_types/Common_types
        // application/octet-stream is the default value for all other cases.
        // An unknown file type should use this type.
        auto constexpr Fallback = "application/octet-stream"sv;
        return Fallback;
    }

    auto const it = std::ranges::max_element(
        size_per_mime_type,
        [](auto const& a, auto const& b) { return a.second < b.second; });
    return it->first;
}

// ---

std::optional<tr_torrent_files::moves_t> tr_torrent_files::plan_moves(
    std::span<std::string_view const> const old_parents,
    std::string_view const parent,
    tr_error* const error) const
{
    auto moves = moves_t{};

    for (tr_file_index_t i = 0, n = file_count(); i < n; ++i)
    {
        auto found = std::optional<FoundFile>{};
        for (auto const& old_parent : old_parents)
        {
            auto other = find(i, &old_parent, 1U);
            if (!other)
            {
                continue;
            }

            // If two folders have the file, only one of the two is the torrent's.
            if (found && !tr_sys_path_is_same(found->filename(), other->filename()))
            {
                set_taken_error(other->filename(), error);
                return {};
            }

            found = std::move(other);
        }

        auto const target = found ? tr_pathbuf{ parent, '/', found->subpath() } : tr_pathbuf{};
        if (found && tr_sys_path_is_same(found->filename(), target))
        {
            continue; // it's already there
        }

        // This includes the names of files that aren't downloaded yet:
        // the torrent would adopt a file that has one, and write to it.
        for (auto const suffix : { ""sv, PartialFileSuffix })
        {
            if (auto const name = tr_pathbuf{ parent, '/', path(i), suffix }; tr_sys_path_exists(name))
            {
                set_taken_error(name, error);
                return {};
            }
        }

        if (found)
        {
            moves.emplace_back(found->filename().sv(), target.sv());
        }
    }

    return moves;
}

bool tr_torrent_files::move(
    std::span<std::string_view const> const old_parents,
    std::string_view parent_in,
    std::string_view parent_name,
    tr_error* error) const
{
    auto const parent = tr_pathbuf{ parent_in };
    auto const is_parent = [&parent](std::string_view const dir)
    {
        return tr_sys_path_is_same(dir, parent);
    };

    if (std::ranges::all_of(old_parents, is_parent))
    {
        return true;
    }

    auto local_error = tr_error{};
    if (error == nullptr)
    {
        error = &local_error;
    }

    auto const moves = plan_moves(old_parents, parent, error);
    if (!moves || !tr_sys_dir_create(parent, TR_SYS_DIR_CREATE_PARENTS, 0777, error))
    {
        return false;
    }

    auto moved = moves_t{};
    for (auto const& [old_path, path] : *moves)
    {
        // On a case-insensitive volume, names that differ only in case
        // share a file, which moves with the first of them.
        if (!tr_sys_path_exists(old_path))
        {
            continue;
        }

        // Checked again for each file: something may have appeared since, or two
        // names may differ only in case and the new folder doesn't tell them apart.
        tr_logAddTrace(fmt::format("Moving file '{:s}' to '{:s}'", old_path, path), parent_name);
        if (move_without_replacing(old_path, path, error))
        {
            moved.emplace_back(old_path, path);
            continue;
        }

        // the torrent stays in its old folders, so its files have to be there too
        for (auto const& [moved_from, moved_to] : std::views::reverse(moved))
        {
            if (auto log_error = tr_error{}; !move_without_replacing(moved_to, moved_from, &log_error))
            {
                tr_logAddError(
                    fmt::format(
                        fmt::runtime(_("Couldn't move '{old_path}' to '{path}': {error} ({error_code})")),
                        fmt::arg("old_path", moved_to),
                        fmt::arg("path", moved_from),
                        fmt::arg("error", log_error.message()),
                        fmt::arg("error_code", log_error.code())),
                    parent_name);
            }
        }

        return false;
    }

    // after moving the files, remove any leftover empty directories
    auto const remove_empty_directories = [](std::string_view const path, tr_error* /*err*/)
    {
        if (is_empty_folder(path))
        {
            // Since the files have already been moved, errors in this step
            // are considered secondary and aren't propagated back in `error`.
            // Log them instead.
            if (auto log_error = tr_error{}; !tr_sys_path_remove(path, &log_error))
            {
                tr_logAddWarn(
                    fmt::format(
                        fmt::runtime(_("Couldn't remove '{path}': {error} ({error_code})")),
                        fmt::arg("path", path),
                        fmt::arg("error", log_error.message()),
                        fmt::arg("error_code", log_error.code())));
            }
        }

        return true;
    };

    for (auto const& old_parent : old_parents)
    {
        // remove() sets the torrent's files aside before it cleans up, so skip
        // a folder that still has some, e.g. because the new folder links to it.
        if (!is_parent(old_parent) && !has_any_local_data(&old_parent, 1U))
        {
            remove(old_parent, parent_name, remove_empty_directories);
        }
    }

    return true;
}

// ---

/**
 * This convoluted code does something (seemingly) simple:
 * remove the torrent's local files.
 *
 * Fun complications:
 * 1. Try to preserve the directory hierarchy in the recycle bin.
 * 2. If there are nontorrent files, don't delete them...
 * 3. ...unless the other files are "junk", such as .DS_Store
 */
void tr_torrent_files::remove(
    std::string_view parent_in,
    std::string_view tmpdir_prefix,
    tr_torrent_remove_func const& func,
    tr_error* error) const
{
    auto const parent = tr_pathbuf{ parent_in };

    // don't try to delete local data if the directory's gone missing
    if (!tr_sys_path_exists(parent))
    {
        return;
    }

    // try to make a tmpdir
    auto tmpdir = tr_pathbuf{ parent, '/', tmpdir_prefix, "__XXXXXX"sv };
    if (!tr_sys_dir_create_temp(std::data(tmpdir), error))
    {
        return;
    }

    // move the local data to the tmpdir
    auto const paths = std::array<std::string_view, 1>{ parent.sv() };
    for (tr_file_index_t idx = 0, n_files = file_count(); idx < n_files; ++idx)
    {
        if (auto const found = find(idx, std::data(paths), std::size(paths)); found)
        {
            // if moving a file fails, give up and let the error propagate
            if (!tr_file_move(found->filename(), tr_pathbuf{ tmpdir, '/', found->subpath() }, false, error))
            {
                return;
            }
        }
    }

    // Make a list of the top-level torrent files & folders
    // because we'll need it below in the 'remove junk' phase
    auto const path = tr_pathbuf{ parent, '/', tmpdir_prefix };
    auto top_files = std::set<std::string>{ std::string{ path } };
    depth_first_walk(
        tmpdir,
        [&parent, &tmpdir, &top_files](std::string_view const filename)
        {
            if (tmpdir != filename)
            {
                top_files.emplace(tr_pathbuf{ parent, '/', tr_sys_path_basename(filename) });
            }
        },
        1);

    auto const func_wrapper = [&error, &func, &tmpdir](std::string_view const filename)
    {
        if (tmpdir != filename)
        {
            func(filename, error);
        }
    };

    // Remove the tmpdir.
    // Since `func` might send files to a recycle bin, try to preserve
    // the folder hierarchy by removing top-level files & folders first.
    // But that can fail -- e.g. `func` might refuse to remove nonempty
    // directories -- so plan B is to remove everything bottom-up.
    depth_first_walk(tmpdir, func_wrapper, 1);
    depth_first_walk(tmpdir, func_wrapper);
    tr_sys_path_remove(tmpdir);

    // OK we've removed the local data.
    // What's left are empty folders, junk, and user-generated files.
    // Remove the first two categories and leave the third alone.
    auto const remove_junk = [](std::string_view const filename)
    {
        if (is_empty_folder(filename) || is_junk_file(filename))
        {
            tr_sys_path_remove(filename);
        }
    };
    for (auto const& filename : top_files)
    {
        depth_first_walk(filename, remove_junk);
    }
}

namespace
{

// `is_unix_reserved_file` and `is_win32_reserved_file` kept as `maybe_unused`
// for potential support of different filesystems on the same OS
[[nodiscard, maybe_unused]] bool is_unix_reserved_file(std::string_view in) noexcept
{
    static auto constexpr ReservedNames = std::array<std::string_view, 2>{
        "."sv,
        ".."sv,
    };
    return (std::ranges::find(ReservedNames, in) != std::ranges::end(ReservedNames));
}

// https://docs.microsoft.com/en-us/windows/win32/fileio/naming-a-file
// Do not use the following reserved names for the name of a file:
// CON, PRN, AUX, NUL, COM1, COM2, COM3, COM4, COM5, COM6, COM7, COM8,
// COM9, LPT1, LPT2, LPT3, LPT4, LPT5, LPT6, LPT7, LPT8, and LPT9.
// Also avoid these names followed immediately by an extension;
// for example, NUL.txt is not recommended.
[[nodiscard, maybe_unused]] bool is_win32_reserved_file(std::string_view in) noexcept
{
    if (std::empty(in))
    {
        return false;
    }

    // Shortcut to avoid extra work below.
    // All the paths below involve filenames that begin with one of these chars
    static auto constexpr ReservedFilesBeginWithOneOf = "ACLNP"sv;
    if (ReservedFilesBeginWithOneOf.find(static_cast<char>(toupper(in.front()))) == std::string_view::npos)
    {
        return false;
    }

    auto in_upper = tr_pathbuf{ in };
    std::ranges::for_each(in_upper, [](auto& ch) { ch = static_cast<char>(toupper(ch)); });
    auto const in_upper_sv = in_upper.sv();

    static auto constexpr ReservedNames = std::array<std::string_view, 22>{
        "AUX"sv,  "CON"sv,  "NUL"sv,  "PRN"sv, //
        "COM1"sv, "COM2"sv, "COM3"sv, "COM4"sv, "COM5"sv, "COM6"sv, "COM7"sv, "COM8"sv, "COM9"sv, //
        "LPT1"sv, "LPT2"sv, "LPT3"sv, "LPT4"sv, "LPT5"sv, "LPT6"sv, "LPT7"sv, "LPT8"sv, "LPT9"sv, //
    };
    if (std::ranges::find(ReservedNames, in_upper_sv) != std::ranges::end(ReservedNames))
    {
        return true;
    }

    static auto constexpr ReservedPrefixes = std::array<std::string_view, 22>{
        "AUX."sv,  "CON."sv,  "NUL."sv,  "PRN."sv, //
        "COM1."sv, "COM2."sv, "COM3."sv, "COM4."sv, "COM5."sv, "COM6."sv, "COM7."sv, "COM8."sv, "COM9."sv, //
        "LPT1."sv, "LPT2."sv, "LPT3."sv, "LPT4."sv, "LPT5."sv, "LPT6."sv, "LPT7."sv, "LPT8."sv, "LPT9."sv, //
    };
    return std::ranges::any_of(
        ReservedPrefixes,
        [in_upper_sv](auto const& prefix) { return tr_strv_starts_with(in_upper_sv, prefix); });
}

[[nodiscard]] bool is_reserved_file(std::string_view in, bool os_specific) noexcept
{
    if (!os_specific)
    {
        return is_unix_reserved_file(in) || is_win32_reserved_file(in);
    }
#ifdef _WIN32
    return is_win32_reserved_file(in);
#else
    return is_unix_reserved_file(in);
#endif
}

// `is_unix_reserved_char` and `is_win32_reserved_char` kept as `maybe_unused`
// for potential support of different filesystems on the same OS
[[nodiscard, maybe_unused]] auto constexpr is_unix_reserved_char([[maybe_unused]] unsigned char ch) noexcept
{
    // TODO: keep this here for future uses
    return false;
}

// https://docs.microsoft.com/en-us/windows/desktop/FileIO/naming-a-file
// Use any character in the current code page for a name, including Unicode
// characters and characters in the extended character set (128–255),
// except for the following:
[[nodiscard, maybe_unused]] auto constexpr is_win32_reserved_char(unsigned char ch) noexcept
{
    switch (ch)
    {
    case '"':
    case '*':
    case ':':
    case '<':
    case '>':
    case '?':
    case '\\':
    case '|':
        return true;
    default:
        return false;
    }
}

[[nodiscard]] auto constexpr is_reserved_char(unsigned char ch, bool os_specific) noexcept
{
    if (ch <= 31 || ch == '/')
    {
        return true;
    }

    if (!os_specific)
    {
        return is_unix_reserved_char(ch) || is_win32_reserved_char(ch);
    }
#ifdef _WIN32
    return is_win32_reserved_char(ch);
#else
    return is_unix_reserved_char(ch);
#endif
}

// https://en.wikipedia.org/wiki/Filename#Comparison_of_filename_limitations
void append_sanitized_component(std::string_view in, tr_pathbuf& out, bool os_specific)
{
#ifdef _WIN32
    // remove leading and trailing spaces
    in = tr_strv_strip(in);

    // remove trailing periods
    while (tr_strv_ends_with(in, '.'))
    {
        in.remove_suffix(1);
    }
#endif

    // replace reserved filenames with an underscore
    if (is_reserved_file(in, os_specific))
    {
        out.append('_');
    }

    // replace reserved characters with an underscore
    auto const add_char = [os_specific](auto ch)
    {
        return is_reserved_char(ch, os_specific) ? '_' : ch;
    };
    std::ranges::transform(in, std::back_inserter(out), add_char);
}

} // namespace

void tr_torrent_files::sanitize_subpath(std::string_view path, tr_pathbuf& append_me, bool os_specific)
{
    auto segment = std::string_view{};
    while (tr_strv_sep(&path, &segment, '/'))
    {
        append_sanitized_component(segment, append_me, os_specific);
        append_me.append('/');
    }

    if (auto const n = std::size(append_me); n > 0)
    {
        append_me.resize(n - 1); // remove trailing slash
    }
}
