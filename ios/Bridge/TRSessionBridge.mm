// This file Copyright © Transmission authors and contributors.
// It may be used under the MIT (SPDX: MIT) license.
// License text can be found in the licenses/ folder.

#import "TRSessionBridge.h"

#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <future>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_set>
#include <vector>

#include <libtransmission/announce-list.h>
#include <libtransmission/error.h>
#include <libtransmission/log.h>
#include <libtransmission/makemeta.h>
#include <libtransmission/magnet-metainfo.h>
#include <libtransmission/quark.h>
#include <libtransmission/rpcimpl.h>
#include <libtransmission/torrent-metainfo.h>
#include <libtransmission/transmission.h>
#include <libtransmission/utils.h>
#include <libtransmission/variant.h>
#include <libtransmission/version.h>

namespace
{

NSString* TRNSStringFromStd(std::string_view sv)
{
    if (sv.empty())
    {
        return @"";
    }

    NSString* str = [[NSString alloc] initWithBytes:sv.data() length:sv.size() encoding:NSUTF8StringEncoding];
    return str ?: @"";
}

NSString* TRNSStringFromCStr(char const* cstr)
{
    if (cstr == nullptr || cstr[0] == '\0')
    {
        return @"";
    }

    NSString* str = [NSString stringWithUTF8String:cstr];
    return str ?: @"";
}

NSDate* _Nullable TRNSDateFromTimeT(time_t t)
{
    if (t <= 0)
    {
        return nil;
    }

    return [NSDate dateWithTimeIntervalSince1970:static_cast<NSTimeInterval>(t)];
}

NSError* TRError(NSInteger code, NSString* message)
{
    return [NSError errorWithDomain:@"org.transmissionbt.transmission.ios" code:code
                           userInfo:@{ NSLocalizedDescriptionKey : message ?: @"Unknown error" }];
}

} // namespace

// MARK: - Snapshot Implementations

@interface TRTorrentSnapshot ()
@property(nonatomic, readwrite) NSInteger torrentId;
@property(nonatomic, copy, readwrite) NSString* hashString;
@property(nonatomic, copy, readwrite) NSString* name;
@property(nonatomic, copy, readwrite) NSString* comment;
@property(nonatomic, copy, readwrite) NSString* creator;
@property(nonatomic, copy, readwrite) NSString* source;
@property(nonatomic, copy, readwrite) NSString* downloadDir;
@property(nonatomic, copy, readwrite) NSString* currentDir;
@property(nonatomic, copy, readwrite) NSString* errorString;

@property(nonatomic, readwrite) TRTorrentActivity activity;
@property(nonatomic, readwrite) TRTorrentErrorType errorType;
@property(nonatomic, readwrite) TRPriority priority;
@property(nonatomic, readwrite) BOOL isPrivate;
@property(nonatomic, readwrite) BOOL isFolder;
@property(nonatomic, readwrite) BOOL hasMetadata;
@property(nonatomic, readwrite) BOOL isFinished;
@property(nonatomic, readwrite) BOOL isStalled;
@property(nonatomic, readwrite) BOOL isSequentialDownload;
@property(nonatomic, readwrite) BOOL canManualAnnounce;

@property(nonatomic, readwrite) uint64_t totalSize;
@property(nonatomic, readwrite) uint64_t sizeWhenDone;
@property(nonatomic, readwrite) uint64_t leftUntilDone;
@property(nonatomic, readwrite) uint64_t desiredAvailable;
@property(nonatomic, readwrite) uint64_t haveValid;
@property(nonatomic, readwrite) uint64_t haveUnchecked;
@property(nonatomic, readwrite) uint64_t downloadedEver;
@property(nonatomic, readwrite) uint64_t uploadedEver;
@property(nonatomic, readwrite) uint64_t corruptEver;
@property(nonatomic, readwrite) uint32_t pieceSize;
@property(nonatomic, readwrite) uint32_t pieceCount;
@property(nonatomic, readwrite) NSUInteger fileCount;
@property(nonatomic, readwrite) NSUInteger trackerCount;
@property(nonatomic, readwrite) NSUInteger webSeedCount;

@property(nonatomic, readwrite) double percentComplete;
@property(nonatomic, readwrite) double percentDone;
@property(nonatomic, readwrite) double metadataPercentComplete;
@property(nonatomic, readwrite) double recheckProgress;
@property(nonatomic, readwrite) double seedRatioPercentDone;
@property(nonatomic, readwrite) double uploadRatio;

@property(nonatomic, readwrite) uint64_t downloadSpeedBytesPerSec;
@property(nonatomic, readwrite) uint64_t uploadSpeedBytesPerSec;

@property(nonatomic, readwrite) NSInteger eta;
@property(nonatomic, readwrite) NSInteger etaIdle;
@property(nonatomic, readwrite) NSUInteger queuePosition;

@property(nonatomic, readwrite) NSInteger peersConnected;
@property(nonatomic, readwrite) NSInteger peersSendingToUs;
@property(nonatomic, readwrite) NSInteger peersGettingFromUs;
@property(nonatomic, readwrite) NSInteger webSeedsSendingToUs;

@property(nonatomic, readwrite) NSInteger peersFromIncoming;
@property(nonatomic, readwrite) NSInteger peersFromLPD;
@property(nonatomic, readwrite) NSInteger peersFromTracker;
@property(nonatomic, readwrite) NSInteger peersFromDHT;
@property(nonatomic, readwrite) NSInteger peersFromPEX;
@property(nonatomic, readwrite) NSInteger peersFromResume;
@property(nonatomic, readwrite) NSInteger peersFromLTEP;

@property(nonatomic, nullable, readwrite) NSDate* addedDate;
@property(nonatomic, nullable, readwrite) NSDate* doneDate;
@property(nonatomic, nullable, readwrite) NSDate* activityDate;
@property(nonatomic, nullable, readwrite) NSDate* dateCreated;
@property(nonatomic, readwrite) NSInteger secondsDownloading;
@property(nonatomic, readwrite) NSInteger secondsSeeding;

@property(nonatomic, readwrite) BOOL usesDownloadLimit;
@property(nonatomic, readwrite) NSUInteger downloadLimitKBps;
@property(nonatomic, readwrite) BOOL usesUploadLimit;
@property(nonatomic, readwrite) NSUInteger uploadLimitKBps;
@property(nonatomic, readwrite) BOOL usesSessionLimits;
@property(nonatomic, readwrite) TRRatioMode ratioMode;
@property(nonatomic, readwrite) double ratioLimit;
@property(nonatomic, readwrite) TRIdleMode idleMode;
@property(nonatomic, readwrite) NSUInteger idleLimitMinutes;
@property(nonatomic, readwrite) NSUInteger peerLimit;
@property(nonatomic, copy, readwrite) NSArray<NSString*>* trackerHosts;
@end

@implementation TRTorrentSnapshot
@end

@interface TRFileSnapshot ()
@property(nonatomic, readwrite) NSUInteger index;
@property(nonatomic, copy, readwrite) NSString* name;
@property(nonatomic, readwrite) uint64_t length;
@property(nonatomic, readwrite) uint64_t have;
@property(nonatomic, readwrite) double progress;
@property(nonatomic, readwrite) TRPriority priority;
@property(nonatomic, readwrite) BOOL wanted;
@end

@implementation TRFileSnapshot
@end

@interface TRTrackerSnapshot ()
@property(nonatomic, readwrite) uint32_t trackerId;
@property(nonatomic, readwrite) NSUInteger tier;
@property(nonatomic, copy, readwrite) NSString* announceURL;
@property(nonatomic, copy, readwrite) NSString* scrapeURL;
@property(nonatomic, copy, readwrite) NSString* hostAndPort;
@property(nonatomic, copy, readwrite) NSString* siteName;
@property(nonatomic, copy, readwrite) NSString* lastAnnounceResult;
@property(nonatomic, copy, readwrite) NSString* lastScrapeResult;
@property(nonatomic, readwrite) TRTrackerState announceState;
@property(nonatomic, readwrite) TRTrackerState scrapeState;
@property(nonatomic, readwrite) BOOL hasAnnounced;
@property(nonatomic, readwrite) BOOL hasScraped;
@property(nonatomic, readwrite) BOOL isBackup;
@property(nonatomic, readwrite) BOOL lastAnnounceSucceeded;
@property(nonatomic, readwrite) BOOL lastAnnounceTimedOut;
@property(nonatomic, readwrite) BOOL lastScrapeSucceeded;
@property(nonatomic, readwrite) NSInteger seederCount;
@property(nonatomic, readwrite) NSInteger leecherCount;
@property(nonatomic, readwrite) NSInteger downloadCount;
@property(nonatomic, readwrite) NSUInteger lastAnnouncePeerCount;
@property(nonatomic, nullable, readwrite) NSDate* lastAnnounceTime;
@property(nonatomic, nullable, readwrite) NSDate* nextAnnounceTime;
@property(nonatomic, nullable, readwrite) NSDate* lastScrapeTime;
@end

@implementation TRTrackerSnapshot
@end

@interface TRPeerSnapshot ()
@property(nonatomic, copy, readwrite) NSString* address;
@property(nonatomic, readwrite) uint16_t port;
@property(nonatomic, copy, readwrite) NSString* clientName;
@property(nonatomic, copy, readwrite) NSString* flagString;
@property(nonatomic, readwrite) double progress;
@property(nonatomic, readwrite) uint64_t rateToClientBytesPerSec;
@property(nonatomic, readwrite) uint64_t rateToPeerBytesPerSec;
@property(nonatomic, readwrite) BOOL isEncrypted;
@property(nonatomic, readwrite) BOOL isUTP;
@property(nonatomic, readwrite) BOOL isIncoming;
@property(nonatomic, readwrite) BOOL isSeed;
@property(nonatomic, readwrite) BOOL isDownloadingFrom;
@property(nonatomic, readwrite) BOOL isUploadingTo;
@end

@implementation TRPeerSnapshot
@end

@interface TRWebSeedSnapshot ()
@property(nonatomic, copy, readwrite) NSString* url;
@property(nonatomic, readwrite) BOOL isDownloading;
@property(nonatomic, readwrite) uint64_t downloadBytesPerSec;
@end

@implementation TRWebSeedSnapshot
@end

@interface TRMetainfoFilePreview ()
@property(nonatomic, readwrite) NSUInteger index;
@property(nonatomic, copy, readwrite) NSString* path;
@property(nonatomic, readwrite) uint64_t length;
@end

@implementation TRMetainfoFilePreview
@end

@interface TRMetainfoPreview ()
@property(nonatomic, copy, readwrite) NSString* name;
@property(nonatomic, copy, readwrite) NSString* hashString;
@property(nonatomic, copy, readwrite) NSString* comment;
@property(nonatomic, copy, readwrite) NSString* creator;
@property(nonatomic, readwrite) uint64_t totalSize;
@property(nonatomic, readwrite) uint32_t pieceSize;
@property(nonatomic, readwrite) uint32_t pieceCount;
@property(nonatomic, readwrite) BOOL isPrivate;
@property(nonatomic, readwrite) BOOL isMagnet;
@property(nonatomic, copy, readwrite) NSArray<TRMetainfoFilePreview*>* files;
@property(nonatomic, copy, readwrite) NSArray<NSString*>* trackers;
@end

@implementation TRMetainfoPreview
@end

@interface TRSessionStatsSnapshot ()
@property(nonatomic, readwrite) double ratio;
@property(nonatomic, readwrite) uint64_t uploadedBytes;
@property(nonatomic, readwrite) uint64_t downloadedBytes;
@property(nonatomic, readwrite) uint64_t filesAdded;
@property(nonatomic, readwrite) uint64_t sessionCount;
@property(nonatomic, readwrite) NSInteger secondsActive;
@end

@implementation TRSessionStatsSnapshot
@end

@interface TRLogEntrySnapshot ()
@property(nonatomic, readwrite) TRLogLevel level;
@property(nonatomic, readwrite) NSDate* timestamp;
@property(nonatomic, copy, readwrite) NSString* name;
@property(nonatomic, copy, readwrite) NSString* message;
@end

@implementation TRLogEntrySnapshot
@end

@interface TRSessionSettingsSnapshot ()
@property(nonatomic, readwrite) NSUInteger blocklistRuleCount;
@end

@implementation TRSessionSettingsSnapshot
@end

@implementation TRTorrentCreatorHandle
{
    std::shared_ptr<tr_metainfo_builder> _builder;
    std::atomic<bool> _cancelled;
}

- (instancetype)initWithBuilder:(std::shared_ptr<tr_metainfo_builder>)builder
{
    if ((self = [super init]))
    {
        _builder = std::move(builder);
        _cancelled.store(false);
    }
    return self;
}

- (void)cancel
{
    _cancelled.store(true);
    if (_builder)
    {
        _builder->cancel_checksums();
    }
}

- (BOOL)isCancelled
{
    return _cancelled.load();
}

@end

// MARK: - TRSessionBridge

@implementation TRSessionBridge
{
    std::mutex _sessionMutex;
    tr_session* _session;
    NSString* _configDir;
    NSString* _defaultDownloadDir;
    std::unordered_set<tr_torrent_id_t> _sequentialTorrentIds;
}

+ (NSString*)shortVersionString
{
    return TRNSStringFromCStr(SHORT_VERSION_STRING);
}

+ (NSString*)longVersionString
{
    return TRNSStringFromCStr(LONG_VERSION_STRING);
}

- (instancetype)initWithConfigDir:(NSString*)configDir downloadDir:(NSString*)downloadDir
{
    if ((self = [super init]))
    {
        _configDir = [configDir copy];
        _defaultDownloadDir = [downloadDir copy];
        _session = nullptr;
    }
    return self;
}

- (void)dealloc
{
    [self stopWithTimeout:2.0];
}

- (BOOL)isRunning
{
    auto const lock = std::lock_guard{ _sessionMutex };
    return _session != nullptr;
}

- (BOOL)start
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session != nullptr)
    {
        return YES;
    }

    tr_lib_init();

    NSFileManager* fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:_configDir withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtPath:_defaultDownloadDir withIntermediateDirectories:YES attributes:nil error:nil];

    // Point libtransmission's built-in HTTP server at the bundled upstream web client
    NSString* bundledWebDir = [[NSBundle mainBundle].resourcePath stringByAppendingPathComponent:@"public_html"];
    if ([fm fileExistsAtPath:[bundledWebDir stringByAppendingPathComponent:@"index.html"]])
    {
        setenv("TRANSMISSION_WEB_HOME", bundledWebDir.UTF8String, 1);
    }

    auto const config_dir_std = std::string{ _configDir.UTF8String };
    auto const download_dir_std = std::string{ _defaultDownloadDir.UTF8String };

    auto app_defaults = tr_sessionGetDefaultSettings();
    if (auto* map = app_defaults.get_if<tr_variant::Map>())
    {
        map->insert_or_assign(TR_KEY_download_dir, download_dir_std);
        map->insert_or_assign(TR_KEY_incomplete_dir, download_dir_std + "/.incomplete");
        map->insert_or_assign(TR_KEY_incomplete_dir_enabled, false);
        map->insert_or_assign(TR_KEY_rename_partial_files, true);
        map->insert_or_assign(TR_KEY_rpc_enabled, false);
        map->insert_or_assign(TR_KEY_port_forwarding_enabled, true);
        map->insert_or_assign(TR_KEY_dht_enabled, true);
        map->insert_or_assign(TR_KEY_pex_enabled, true);
        map->insert_or_assign(TR_KEY_lpd_enabled, true);
        map->insert_or_assign(TR_KEY_utp_enabled, true);
    }

    auto settings = tr_sessionLoadSettings(config_dir_std, &app_defaults);

    // Ensure download_dir points inside this sandbox (iOS container UUID can change across launches)
    if (auto* map = settings.get_if<tr_variant::Map>())
    {
        auto current_dl = map->value_if<std::string_view>(TR_KEY_download_dir);
        BOOL needsReset = YES;
        if (current_dl && !current_dl->empty())
        {
            NSString* candidate = TRNSStringFromStd(*current_dl);
            if ([candidate hasPrefix:NSHomeDirectory()])
            {
                needsReset = NO;
            }
        }
        if (needsReset)
        {
            map->insert_or_assign(TR_KEY_download_dir, download_dir_std);
        }

        auto current_inc = map->value_if<std::string_view>(TR_KEY_incomplete_dir);
        if (!current_inc || current_inc->empty() || ![TRNSStringFromStd(*current_inc) hasPrefix:NSHomeDirectory()])
        {
            map->insert_or_assign(TR_KEY_incomplete_dir, download_dir_std + "/.incomplete");
        }
    }

    tr_logSetLevel(TR_LOG_INFO);
    tr_logSetQueueEnabled(true);

    _session = tr_sessionInit(config_dir_std, true, settings);
    if (_session == nullptr)
    {
        return NO;
    }

    // Load previously saved torrents
    tr_ctor* ctor = tr_ctorNew(_session);
    tr_sessionLoadTorrents(_session, ctor);
    tr_ctorFree(ctor);

    // Wire session callbacks to main queue
    __weak TRSessionBridge* weakSelf = self;

    tr_sessionSetCompletenessCallback(
        _session,
        [weakSelf](tr_torrent_id_t tor_id, tr_completeness completeness, bool was_running)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                TRSessionBridge* strongSelf = weakSelf;
                if (strongSelf != nil && strongSelf.onTorrentCompleted != nil)
                {
                    strongSelf.onTorrentCompleted(static_cast<NSInteger>(tor_id), static_cast<TRCompleteness>(completeness), was_running ? YES : NO);
                }
            });
        });

    tr_sessionSetMetadataCallback(
        _session,
        [weakSelf](tr_torrent_id_t tor_id)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                TRSessionBridge* strongSelf = weakSelf;
                if (strongSelf != nil && strongSelf.onMetadataRetrieved != nil)
                {
                    strongSelf.onMetadataRetrieved(static_cast<NSInteger>(tor_id));
                }
            });
        });

    tr_sessionSetRatioLimitHitCallback(
        _session,
        [weakSelf](tr_torrent_id_t tor_id)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                TRSessionBridge* strongSelf = weakSelf;
                if (strongSelf != nil && strongSelf.onRatioLimitHit != nil)
                {
                    strongSelf.onRatioLimitHit(static_cast<NSInteger>(tor_id));
                }
            });
        });

    tr_sessionSetIdleLimitHitCallback(
        _session,
        [weakSelf](tr_torrent_id_t tor_id)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                TRSessionBridge* strongSelf = weakSelf;
                if (strongSelf != nil && strongSelf.onIdleLimitHit != nil)
                {
                    strongSelf.onIdleLimitHit(static_cast<NSInteger>(tor_id));
                }
            });
        });

    tr_sessionSetAltSpeedFunc(
        _session,
        [weakSelf](bool active, bool user_driven)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                TRSessionBridge* strongSelf = weakSelf;
                if (strongSelf != nil && strongSelf.onAltSpeedChanged != nil)
                {
                    strongSelf.onAltSpeedChanged(active ? YES : NO, user_driven ? YES : NO);
                }
            });
        });

    tr_sessionSetRPCCallback(
        _session,
        [weakSelf](tr_rpc_callback_type /*type*/, std::optional<tr_torrent_id_t> /*tor_id*/) -> tr_rpc_callback_status
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                TRSessionBridge* strongSelf = weakSelf;
                if (strongSelf != nil && strongSelf.onRPCChanged != nil)
                {
                    strongSelf.onRPCChanged();
                }
            });
            return TR_RPC_OK;
        });

    return YES;
}

- (void)stopWithTimeout:(double)timeoutSeconds
{
    tr_session* sessionToClose = nullptr;
    NSString* configDir = nil;

    {
        auto const lock = std::lock_guard{ _sessionMutex };
        sessionToClose = _session;
        _session = nullptr;
        configDir = _configDir;
    }

    if (sessionToClose != nullptr)
    {
        auto settings = tr_sessionGetSettings(sessionToClose);
        tr_sessionSaveSettings(sessionToClose, configDir.UTF8String, settings);
        tr_sessionClose(sessionToClose, timeoutSeconds);
    }
}

- (void)saveSettings
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return;
    }

    auto settings = tr_sessionGetSettings(_session);
    tr_sessionSaveSettings(_session, _configDir.UTF8String, settings);
}

// MARK: - Metainfo Inspection

+ (nullable TRMetainfoPreview*)inspectTorrentData:(NSData*)data error:(NSError* _Nullable* _Nullable)error
{
    if (data.length == 0)
    {
        if (error != nullptr)
        {
            *error = TRError(1, @"The torrent file is empty.");
        }
        return nil;
    }

    tr_torrent_metainfo metainfo;
    tr_error tr_err;
    auto const sv = std::string_view{ static_cast<char const*>(data.bytes), static_cast<size_t>(data.length) };
    if (!metainfo.parse_benc(sv, &tr_err))
    {
        if (error != nullptr)
        {
            NSString* msg = tr_err ? TRNSStringFromStd(tr_err.message()) : @"Invalid .torrent file.";
            *error = TRError(2, msg);
        }
        return nil;
    }

    TRMetainfoPreview* preview = [[TRMetainfoPreview alloc] init];
    preview.name = TRNSStringFromStd(metainfo.name());
    preview.hashString = TRNSStringFromStd(metainfo.info_hash_string().sv());
    preview.comment = TRNSStringFromStd(metainfo.comment());
    preview.creator = TRNSStringFromStd(metainfo.creator());
    preview.totalSize = metainfo.total_size();
    preview.pieceSize = metainfo.piece_size();
    preview.pieceCount = metainfo.piece_count();
    preview.isPrivate = metainfo.is_private() ? YES : NO;
    preview.isMagnet = NO;

    NSMutableArray<TRMetainfoFilePreview*>* files = [NSMutableArray arrayWithCapacity:metainfo.file_count()];
    for (tr_file_index_t i = 0; i < metainfo.file_count(); ++i)
    {
        TRMetainfoFilePreview* f = [[TRMetainfoFilePreview alloc] init];
        f.index = static_cast<NSUInteger>(i);
        f.path = TRNSStringFromStd(metainfo.file_subpath(i));
        f.length = metainfo.file_size(i);
        [files addObject:f];
    }
    preview.files = files;

    NSMutableArray<NSString*>* trackers = [NSMutableArray array];
    auto const& al = metainfo.announce_list();
    for (size_t i = 0; i < std::size(al); ++i)
    {
        [trackers addObject:TRNSStringFromStd(al.at(i).announce.sv())];
    }
    preview.trackers = trackers;

    return preview;
}

+ (nullable TRMetainfoPreview*)inspectMagnetLink:(NSString*)magnet error:(NSError* _Nullable* _Nullable)error
{
    if (magnet.length == 0)
    {
        if (error != nullptr)
        {
            *error = TRError(3, @"Magnet link is empty.");
        }
        return nil;
    }

    tr_magnet_metainfo metainfo;
    tr_error tr_err;
    if (!metainfo.parseMagnet(magnet.UTF8String, &tr_err))
    {
        if (error != nullptr)
        {
            NSString* msg = tr_err ? TRNSStringFromStd(tr_err.message()) : @"Invalid magnet link.";
            *error = TRError(4, msg);
        }
        return nil;
    }

    TRMetainfoPreview* preview = [[TRMetainfoPreview alloc] init];
    preview.name = metainfo.name().empty() ? TRNSStringFromStd(metainfo.info_hash_string().sv()) : TRNSStringFromStd(metainfo.name());
    preview.hashString = TRNSStringFromStd(metainfo.info_hash_string().sv());
    preview.comment = @"";
    preview.creator = @"";
    preview.totalSize = 0;
    preview.pieceSize = 0;
    preview.pieceCount = 0;
    preview.isPrivate = NO;
    preview.isMagnet = YES;
    preview.files = @[];

    NSMutableArray<NSString*>* trackers = [NSMutableArray array];
    auto const& al = metainfo.announce_list();
    for (size_t i = 0; i < std::size(al); ++i)
    {
        [trackers addObject:TRNSStringFromStd(al.at(i).announce.sv())];
    }
    preview.trackers = trackers;

    return preview;
}

// MARK: - Adding Torrents

- (NSInteger)addTorrentData:(NSData*)data
                downloadDir:(nullable NSString*)downloadDir
                     paused:(BOOL)paused
                   priority:(TRPriority)priority
        unwantedFileIndexes:(nullable NSIndexSet*)unwantedFileIndexes
              duplicateName:(NSString* _Nullable* _Nullable)duplicateName
                      error:(NSError* _Nullable* _Nullable)error
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        if (error != nullptr)
        {
            *error = TRError(10, @"Transmission session is not running.");
        }
        return -1;
    }

    tr_ctor* ctor = tr_ctorNew(_session);
    tr_error tr_err;
    bool const parsed = tr_ctorSetMetainfo(ctor, static_cast<char const*>(data.bytes), static_cast<size_t>(data.length), &tr_err);

    if (!parsed)
    {
        tr_ctorFree(ctor);
        if (error != nullptr)
        {
            *error = TRError(11, tr_err ? TRNSStringFromStd(tr_err.message()) : @"Could not parse torrent data.");
        }
        return -1;
    }

    if (downloadDir.length > 0)
    {
        [[NSFileManager defaultManager] createDirectoryAtPath:downloadDir withIntermediateDirectories:YES attributes:nil error:nil];
        tr_ctorSetDownloadDir(ctor, TR_FORCE, downloadDir.UTF8String);
    }

    tr_ctorSetPaused(ctor, TR_FORCE, paused ? true : false);

    tr_torrent* duplicate = nullptr;
    tr_torrent* tor = tr_torrentNew(ctor, &duplicate);
    tr_ctorFree(ctor);

    if (duplicate != nullptr)
    {
        if (duplicateName != nullptr)
        {
            *duplicateName = TRNSStringFromStd(tr_torrentName(duplicate));
        }
        if (error != nullptr)
        {
            *error = TRError(
                12,
                [NSString stringWithFormat:@"Torrent \"%@\" is already in the transfer list.", TRNSStringFromStd(tr_torrentName(duplicate))]);
        }
        return -1;
    }

    if (tor == nullptr)
    {
        if (error != nullptr)
        {
            *error = TRError(13, @"Could not add torrent.");
        }
        return -1;
    }

    tr_torrentSetPriority(tor, static_cast<tr_priority_t>(priority));

    if (unwantedFileIndexes != nil && unwantedFileIndexes.count > 0)
    {
        std::vector<tr_file_index_t> unwanted;
        unwanted.reserve(unwantedFileIndexes.count);
        for (NSUInteger idx = unwantedFileIndexes.firstIndex; idx != NSNotFound; idx = [unwantedFileIndexes indexGreaterThanIndex:idx])
        {
            unwanted.push_back(static_cast<tr_file_index_t>(idx));
        }
        tr_torrentSetFileDLs(tor, unwanted.data(), unwanted.size(), false);
    }

    return static_cast<NSInteger>(tr_torrentId(tor));
}

- (NSInteger)addMagnetLink:(NSString*)magnetLink
               downloadDir:(nullable NSString*)downloadDir
                    paused:(BOOL)paused
                  priority:(TRPriority)priority
             duplicateName:(NSString* _Nullable* _Nullable)duplicateName
                     error:(NSError* _Nullable* _Nullable)error
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        if (error != nullptr)
        {
            *error = TRError(10, @"Transmission session is not running.");
        }
        return -1;
    }

    tr_ctor* ctor = tr_ctorNew(_session);
    tr_error tr_err;
    if (!tr_ctorSetMetainfoFromMagnetLink(ctor, magnetLink.UTF8String, &tr_err))
    {
        tr_ctorFree(ctor);
        if (error != nullptr)
        {
            *error = TRError(14, tr_err ? TRNSStringFromStd(tr_err.message()) : @"Invalid magnet link.");
        }
        return -1;
    }

    if (downloadDir.length > 0)
    {
        [[NSFileManager defaultManager] createDirectoryAtPath:downloadDir withIntermediateDirectories:YES attributes:nil error:nil];
        tr_ctorSetDownloadDir(ctor, TR_FORCE, downloadDir.UTF8String);
    }

    tr_ctorSetPaused(ctor, TR_FORCE, paused ? true : false);

    tr_torrent* duplicate = nullptr;
    tr_torrent* tor = tr_torrentNew(ctor, &duplicate);
    tr_ctorFree(ctor);

    if (duplicate != nullptr)
    {
        if (duplicateName != nullptr)
        {
            *duplicateName = TRNSStringFromStd(tr_torrentName(duplicate));
        }
        if (error != nullptr)
        {
            *error = TRError(
                12,
                [NSString stringWithFormat:@"Torrent \"%@\" is already in the transfer list.", TRNSStringFromStd(tr_torrentName(duplicate))]);
        }
        return -1;
    }

    if (tor == nullptr)
    {
        if (error != nullptr)
        {
            *error = TRError(15, @"Could not add magnet link.");
        }
        return -1;
    }

    tr_torrentSetPriority(tor, static_cast<tr_priority_t>(priority));
    return static_cast<NSInteger>(tr_torrentId(tor));
}

// MARK: - Torrent Creation

+ (TRTorrentCreatorHandle*)createTorrentFromPath:(NSString*)sourcePath
                                      outputPath:(NSString*)outputPath
                                        trackers:(NSArray<NSArray<NSString*>*>*)trackerTiers
                                         comment:(nullable NSString*)comment
                                          source:(nullable NSString*)source
                                       pieceSize:(uint32_t)pieceSize
                                       isPrivate:(BOOL)isPrivate
                                       anonymize:(BOOL)anonymize
                                        progress:(void (^)(double progress))progressHandler
                                      completion:(void (^)(BOOL success, NSString* _Nullable errorMessage))completion
{
    auto builder = std::make_shared<tr_metainfo_builder>(sourcePath.UTF8String);

    tr_announce_list announce_list;
    tr_tracker_tier_t tier_index = 0;
    for (NSArray<NSString*>* tier in trackerTiers)
    {
        bool added_in_tier = false;
        for (NSString* raw in tier)
        {
            NSString* trimmed = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (trimmed.length > 0)
            {
                announce_list.add(trimmed.UTF8String, tier_index);
                added_in_tier = true;
            }
        }
        if (added_in_tier)
        {
            ++tier_index;
        }
    }
    builder->set_announce_list(std::move(announce_list));

    if (comment.length > 0)
    {
        builder->set_comment(comment.UTF8String);
    }
    if (source.length > 0)
    {
        builder->set_source(source.UTF8String);
    }
    if (pieceSize > 0)
    {
        builder->set_piece_size(pieceSize);
    }
    builder->set_private(isPrivate ? true : false);
    builder->set_anonymize(anonymize ? true : false);

    TRTorrentCreatorHandle* handle = [[TRTorrentCreatorHandle alloc] initWithBuilder:builder];
    NSString* outPathCopy = [outputPath copy];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        auto fut = builder->make_checksums();
        while (fut.wait_for(std::chrono::milliseconds{ 100 }) != std::future_status::ready)
        {
            auto const [done_pieces, total_pieces] = builder->checksum_status();
            double const pct = total_pieces > 0 ? static_cast<double>(done_pieces) / static_cast<double>(total_pieces) : 0.0;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (progressHandler != nil)
                {
                    progressHandler(pct);
                }
            });
        }

        auto err = fut.get();
        if (err)
        {
            NSString* msg = TRNSStringFromStd(err.message());
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(NO, msg);
            });
            return;
        }

        tr_error save_err;
        bool const saved = builder->save(outPathCopy.UTF8String, &save_err);
        NSString* save_msg = save_err ? TRNSStringFromStd(save_err.message()) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (progressHandler != nil && saved)
            {
                progressHandler(1.0);
            }
            completion(saved ? YES : NO, save_msg);
        });
    });

    return handle;
}

// MARK: - Snapshot Helpers

- (TRTorrentSnapshot*)snapshotForTorrent:(tr_torrent*)tor stat:(tr_stat const&)st
{
    auto const view = tr_torrentView(tor);

    TRTorrentSnapshot* snap = [[TRTorrentSnapshot alloc] init];
    snap.torrentId = static_cast<NSInteger>(st.id);
    snap.hashString = TRNSStringFromCStr(view.hash_string);
    snap.name = TRNSStringFromCStr(view.name);
    snap.comment = TRNSStringFromCStr(view.comment);
    snap.creator = TRNSStringFromCStr(view.creator);
    snap.source = TRNSStringFromCStr(view.source);
    snap.downloadDir = TRNSStringFromStd(tr_torrentGetDownloadDir(tor));
    snap.currentDir = TRNSStringFromStd(tr_torrentGetCurrentDir(tor));
    snap.errorString = TRNSStringFromStd(st.error_string);

    snap.activity = static_cast<TRTorrentActivity>(st.activity);
    snap.errorType = static_cast<TRTorrentErrorType>(st.error);
    snap.priority = static_cast<TRPriority>(tr_torrentGetPriority(tor));
    snap.isPrivate = view.is_private ? YES : NO;
    snap.isFolder = view.is_folder ? YES : NO;
    snap.hasMetadata = tr_torrentHasMetadata(tor) ? YES : NO;
    snap.isFinished = st.finished ? YES : NO;
    snap.isStalled = st.is_stalled ? YES : NO;
    snap.isSequentialDownload = (_sequentialTorrentIds.count(st.id) > 0) ? YES : NO;
    snap.canManualAnnounce = tr_torrentCanManualUpdate(tor) ? YES : NO;

    snap.totalSize = view.total_size;
    snap.sizeWhenDone = st.size_when_done;
    snap.leftUntilDone = st.left_until_done;
    snap.desiredAvailable = st.desired_available;
    snap.haveValid = st.have_valid;
    snap.haveUnchecked = st.have_unchecked;
    snap.downloadedEver = st.downloaded_ever;
    snap.uploadedEver = st.uploaded_ever;
    snap.corruptEver = st.corrupt_ever;
    snap.pieceSize = view.piece_size;
    snap.pieceCount = view.n_pieces;
    snap.fileCount = tr_torrentFileCount(tor);
    snap.trackerCount = tr_torrentTrackerCount(tor);
    snap.webSeedCount = tr_torrentWebseedCount(tor);

    snap.percentComplete = std::isfinite(st.percent_complete) ? st.percent_complete : 0.0;
    snap.percentDone = std::isfinite(st.percent_done) ? st.percent_done : 0.0;
    snap.metadataPercentComplete = std::isfinite(st.metadata_percent_complete) ? st.metadata_percent_complete : 0.0;
    snap.recheckProgress = std::isfinite(st.recheck_progress) ? st.recheck_progress : 0.0;
    snap.seedRatioPercentDone = std::isfinite(st.seed_ratio_percent_done) ? st.seed_ratio_percent_done : 0.0;
    snap.uploadRatio = std::isfinite(st.upload_ratio) ? st.upload_ratio : -1.0;

    snap.downloadSpeedBytesPerSec = st.piece_download_speed.base_quantity();
    snap.uploadSpeedBytesPerSec = st.piece_upload_speed.base_quantity();

    snap.eta = static_cast<NSInteger>(st.eta);
    snap.etaIdle = static_cast<NSInteger>(st.eta_idle);
    snap.queuePosition = st.queue_position;

    snap.peersConnected = st.peers_connected;
    snap.peersSendingToUs = st.peers_sending_to_us;
    snap.peersGettingFromUs = st.peers_getting_from_us;
    snap.webSeedsSendingToUs = st.webseeds_sending_to_us;

    snap.peersFromIncoming = st.peers_from[TR_PEER_FROM_INCOMING];
    snap.peersFromLPD = st.peers_from[TR_PEER_FROM_LPD];
    snap.peersFromTracker = st.peers_from[TR_PEER_FROM_TRACKER];
    snap.peersFromDHT = st.peers_from[TR_PEER_FROM_DHT];
    snap.peersFromPEX = st.peers_from[TR_PEER_FROM_PEX];
    snap.peersFromResume = st.peers_from[TR_PEER_FROM_RESUME];
    snap.peersFromLTEP = st.peers_from[TR_PEER_FROM_LTEP];

    snap.addedDate = TRNSDateFromTimeT(st.added_date);
    snap.doneDate = TRNSDateFromTimeT(st.done_date);
    snap.activityDate = TRNSDateFromTimeT(st.activity_date);
    snap.dateCreated = TRNSDateFromTimeT(view.date_created);
    snap.secondsDownloading = static_cast<NSInteger>(st.seconds_downloading);
    snap.secondsSeeding = static_cast<NSInteger>(st.seconds_seeding);

    snap.usesDownloadLimit = tr_torrentUsesSpeedLimit(tor, tr_direction::Down) ? YES : NO;
    snap.downloadLimitKBps = tr_torrentGetSpeedLimit_KBps(tor, tr_direction::Down);
    snap.usesUploadLimit = tr_torrentUsesSpeedLimit(tor, tr_direction::Up) ? YES : NO;
    snap.uploadLimitKBps = tr_torrentGetSpeedLimit_KBps(tor, tr_direction::Up);
    snap.usesSessionLimits = tr_torrentUsesSessionLimits(tor) ? YES : NO;
    snap.ratioMode = static_cast<TRRatioMode>(tr_torrentGetRatioMode(tor));
    snap.ratioLimit = tr_torrentGetRatioLimit(tor);
    snap.idleMode = static_cast<TRIdleMode>(tr_torrentGetIdleMode(tor));
    snap.idleLimitMinutes = tr_torrentGetIdleLimit(tor);
    snap.peerLimit = tr_torrentGetPeerLimit(tor);

    NSMutableArray<NSString*>* hosts = [NSMutableArray arrayWithCapacity:snap.trackerCount];
    for (size_t i = 0; i < snap.trackerCount; ++i)
    {
        auto const tv = tr_torrentTracker(tor, i);
        NSString* host = TRNSStringFromCStr(tv.host_and_port);
        if (host.length > 0)
        {
            [hosts addObject:host];
        }
    }
    snap.trackerHosts = hosts;

    return snap;
}

- (NSArray<TRTorrentSnapshot*>*)allTorrents
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return @[];
    }

    size_t const count = tr_sessionGetAllTorrents(_session, nullptr, 0);
    if (count == 0)
    {
        return @[];
    }

    std::vector<tr_torrent*> torrents(count);
    size_t const actual = tr_sessionGetAllTorrents(_session, torrents.data(), torrents.size());
    torrents.resize(actual);

    if (torrents.empty())
    {
        return @[];
    }

    auto const stats = tr_torrentStat(torrents.data(), torrents.size());
    NSMutableArray<TRTorrentSnapshot*>* result = [NSMutableArray arrayWithCapacity:torrents.size()];
    for (size_t i = 0; i < torrents.size() && i < stats.size(); ++i)
    {
        [result addObject:[self snapshotForTorrent:torrents[i] stat:stats[i]]];
    }

    return result;
}

- (nullable TRTorrentSnapshot*)torrentWithId:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return nil;
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr)
    {
        return nil;
    }

    auto const st = tr_torrentStat(tor);
    return [self snapshotForTorrent:tor stat:st];
}

- (NSArray<TRFileSnapshot*>*)filesForTorrentId:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return @[];
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr)
    {
        return @[];
    }

    size_t const count = tr_torrentFileCount(tor);
    NSMutableArray<TRFileSnapshot*>* result = [NSMutableArray arrayWithCapacity:count];
    for (tr_file_index_t i = 0; i < count; ++i)
    {
        auto const fv = tr_torrentFile(tor, i);
        TRFileSnapshot* snap = [[TRFileSnapshot alloc] init];
        snap.index = static_cast<NSUInteger>(i);
        snap.name = TRNSStringFromCStr(fv.name);
        snap.length = fv.length;
        snap.have = fv.have;
        snap.progress = std::isfinite(fv.progress) ? fv.progress : 0.0;
        snap.priority = static_cast<TRPriority>(fv.priority);
        snap.wanted = fv.wanted ? YES : NO;
        [result addObject:snap];
    }
    return result;
}

- (NSArray<TRTrackerSnapshot*>*)trackersForTorrentId:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return @[];
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr)
    {
        return @[];
    }

    size_t const count = tr_torrentTrackerCount(tor);
    NSMutableArray<TRTrackerSnapshot*>* result = [NSMutableArray arrayWithCapacity:count];
    for (size_t i = 0; i < count; ++i)
    {
        auto const tv = tr_torrentTracker(tor, i);
        TRTrackerSnapshot* snap = [[TRTrackerSnapshot alloc] init];
        snap.trackerId = tv.id;
        snap.tier = tv.tier;
        snap.announceURL = TRNSStringFromCStr(tv.announce);
        snap.scrapeURL = TRNSStringFromCStr(tv.scrape);
        snap.hostAndPort = TRNSStringFromCStr(tv.host_and_port);
        snap.siteName = TRNSStringFromCStr(tv.sitename);
        snap.lastAnnounceResult = TRNSStringFromCStr(tv.lastAnnounceResult);
        snap.lastScrapeResult = TRNSStringFromCStr(tv.lastScrapeResult);
        snap.announceState = static_cast<TRTrackerState>(tv.announceState);
        snap.scrapeState = static_cast<TRTrackerState>(tv.scrapeState);
        snap.hasAnnounced = tv.hasAnnounced ? YES : NO;
        snap.hasScraped = tv.hasScraped ? YES : NO;
        snap.isBackup = tv.isBackup ? YES : NO;
        snap.lastAnnounceSucceeded = tv.lastAnnounceSucceeded ? YES : NO;
        snap.lastAnnounceTimedOut = tv.lastAnnounceTimedOut ? YES : NO;
        snap.lastScrapeSucceeded = tv.lastScrapeSucceeded ? YES : NO;
        snap.seederCount = static_cast<NSInteger>(tv.seederCount);
        snap.leecherCount = static_cast<NSInteger>(tv.leecherCount);
        snap.downloadCount = static_cast<NSInteger>(tv.downloadCount);
        snap.lastAnnouncePeerCount = tv.lastAnnouncePeerCount;
        snap.lastAnnounceTime = TRNSDateFromTimeT(tv.lastAnnounceTime);
        snap.nextAnnounceTime = TRNSDateFromTimeT(tv.nextAnnounceTime);
        snap.lastScrapeTime = TRNSDateFromTimeT(tv.lastScrapeTime);
        [result addObject:snap];
    }
    return result;
}

- (NSArray<TRPeerSnapshot*>*)peersForTorrentId:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return @[];
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr)
    {
        return @[];
    }

    auto const peers = tr_torrentPeers(tor);
    NSMutableArray<TRPeerSnapshot*>* result = [NSMutableArray arrayWithCapacity:peers.size()];
    for (auto const& p : peers)
    {
        TRPeerSnapshot* snap = [[TRPeerSnapshot alloc] init];
        snap.address = TRNSStringFromStd(p.addr);
        snap.port = p.port;
        snap.clientName = TRNSStringFromStd(p.user_agent);
        snap.flagString = TRNSStringFromStd(p.flag_str);
        snap.progress = std::isfinite(p.progress) ? p.progress : 0.0;
        snap.rateToClientBytesPerSec = p.rate_to_client.base_quantity();
        snap.rateToPeerBytesPerSec = p.rate_to_peer.base_quantity();
        snap.isEncrypted = p.is_encrypted ? YES : NO;
        snap.isUTP = p.is_utp ? YES : NO;
        snap.isIncoming = p.is_incoming ? YES : NO;
        snap.isSeed = p.is_seed ? YES : NO;
        snap.isDownloadingFrom = p.is_downloading_from ? YES : NO;
        snap.isUploadingTo = p.is_uploading_to ? YES : NO;
        [result addObject:snap];
    }
    return result;
}

- (NSArray<TRWebSeedSnapshot*>*)webSeedsForTorrentId:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return @[];
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr)
    {
        return @[];
    }

    size_t const count = tr_torrentWebseedCount(tor);
    NSMutableArray<TRWebSeedSnapshot*>* result = [NSMutableArray arrayWithCapacity:count];
    for (size_t i = 0; i < count; ++i)
    {
        auto const w = tr_torrentWebseed(tor, i);
        TRWebSeedSnapshot* snap = [[TRWebSeedSnapshot alloc] init];
        snap.url = TRNSStringFromCStr(w.url);
        snap.isDownloading = w.is_downloading ? YES : NO;
        snap.downloadBytesPerSec = w.download_bytes_per_second;
        [result addObject:snap];
    }
    return result;
}

- (NSArray<NSNumber*>*)pieceCompletenessForTorrentId:(NSInteger)torrentId cellCount:(NSInteger)cellCount
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr || cellCount <= 0)
    {
        return @[];
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr || !tr_torrentHasMetadata(tor))
    {
        return @[];
    }

    auto const view = tr_torrentView(tor);
    int const n = static_cast<int>(std::min<uint64_t>(view.n_pieces, static_cast<uint64_t>(cellCount)));
    if (n <= 0)
    {
        return @[];
    }

    std::vector<float> tab(static_cast<size_t>(n), 0.0F);
    tr_torrentAmountFinished(tor, tab.data(), n);

    NSMutableArray<NSNumber*>* out = [NSMutableArray arrayWithCapacity:static_cast<NSUInteger>(n)];
    for (float val : tab)
    {
        [out addObject:@(val)];
    }
    return out;
}

- (NSArray<NSNumber*>*)pieceAvailabilityForTorrentId:(NSInteger)torrentId cellCount:(NSInteger)cellCount
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr || cellCount <= 0)
    {
        return @[];
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr || !tr_torrentHasMetadata(tor))
    {
        return @[];
    }

    auto const view = tr_torrentView(tor);
    int const n = static_cast<int>(std::min<uint64_t>(view.n_pieces, static_cast<uint64_t>(cellCount)));
    if (n <= 0)
    {
        return @[];
    }

    std::vector<int8_t> tab(static_cast<size_t>(n), 0);
    tr_torrentAvailability(tor, tab.data(), n);

    NSMutableArray<NSNumber*>* out = [NSMutableArray arrayWithCapacity:static_cast<NSUInteger>(n)];
    for (int8_t val : tab)
    {
        [out addObject:@(val)];
    }
    return out;
}

- (nullable NSString*)filePathForTorrentId:(NSInteger)torrentId fileIndex:(NSUInteger)fileIndex
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return nil;
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr)
    {
        return nil;
    }

    auto const path = tr_torrentFindFile(tor, static_cast<tr_file_index_t>(fileIndex));
    return path.empty() ? nil : TRNSStringFromStd(path);
}

- (nullable NSString*)torrentFilePathForTorrentId:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return nil;
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr)
    {
        return nil;
    }

    auto const path = tr_torrentFilename(tor);
    return path.empty() ? nil : TRNSStringFromStd(path);
}

- (nullable NSString*)magnetLinkForTorrentId:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return nil;
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr)
    {
        return nil;
    }

    return TRNSStringFromStd(tr_torrentGetMagnetLink(tor));
}

- (NSString*)trackerListStringForTorrentId:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return @"";
    }

    tr_torrent* tor = tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId));
    if (tor == nullptr)
    {
        return @"";
    }

    return TRNSStringFromStd(tr_torrentGetTrackerList(tor));
}

// MARK: - Torrent Controls

- (void)startTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentStart(tor);
    }
}

- (void)startTorrentNow:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentStartNow(tor);
    }
}

- (void)stopTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentStop(tor);
    }
}

- (void)verifyTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentVerify(tor);
    }
}

- (void)reannounceTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentManualUpdate(tor);
    }
}

- (void)removeTorrent:(NSInteger)torrentId deleteLocalData:(BOOL)deleteLocalData
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentRemove(tor, deleteLocalData ? true : false);
    }
}

- (void)renameTorrent:(NSInteger)torrentId
              oldPath:(NSString*)oldPath
              newName:(NSString*)newName
           completion:(void (^)(BOOL success, NSString* _Nullable errorMessage))completion
{
    auto const lock = std::lock_guard{ _sessionMutex };
    auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr;
    if (tor == nullptr)
    {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(NO, @"Torrent not found.");
        });
        return;
    }

    tr_torrentRenamePath(
        tor,
        oldPath.UTF8String,
        newName.UTF8String,
        [completion](tr_torrent_id_t /*id*/, std::string_view /*old*/, std::string_view /*new_name*/, tr_error const& err)
        {
            BOOL const ok = !err;
            NSString* msg = err ? TRNSStringFromStd(err.message()) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(ok, msg);
            });
        });
}

- (void)moveTorrent:(NSInteger)torrentId toDirectory:(NSString*)directory moveData:(BOOL)moveData
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
        tr_torrentSetLocation(tor, directory.UTF8String, moveData ? true : false, nullptr);
    }
}

- (void)setQueuePosition:(NSUInteger)position forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentSetQueuePosition(tor, static_cast<size_t>(position));
    }
}

- (void)setPriority:(TRPriority)priority forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentSetPriority(tor, static_cast<tr_priority_t>(priority));
    }
}

- (void)setSequentialDownload:(BOOL)enabled forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return;
    }

    auto const tid = static_cast<tr_torrent_id_t>(torrentId);
    if (enabled)
    {
        _sequentialTorrentIds.insert(tid);
    }
    else
    {
        _sequentialTorrentIds.erase(tid);
    }

    std::string const rpc = std::string{ R"({"jsonrpc":"2.0","method":"torrent_set","params":{"ids":[)" } +
        std::to_string(tid) + R"(],"sequential_download":)" + (enabled ? "true" : "false") + "}}";
    tr_rpc_request_exec(_session, rpc);
}

- (void)setFileIndexes:(NSIndexSet*)indexes wanted:(BOOL)wanted forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr;
    if (tor == nullptr || indexes.count == 0)
    {
        return;
    }

    std::vector<tr_file_index_t> vec;
    vec.reserve(indexes.count);
    for (NSUInteger idx = indexes.firstIndex; idx != NSNotFound; idx = [indexes indexGreaterThanIndex:idx])
    {
        vec.push_back(static_cast<tr_file_index_t>(idx));
    }
    tr_torrentSetFileDLs(tor, vec.data(), vec.size(), wanted ? true : false);
}

- (void)setFileIndexes:(NSIndexSet*)indexes priority:(TRPriority)priority forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr;
    if (tor == nullptr || indexes.count == 0)
    {
        return;
    }

    std::vector<tr_file_index_t> vec;
    vec.reserve(indexes.count);
    for (NSUInteger idx = indexes.firstIndex; idx != NSNotFound; idx = [indexes indexGreaterThanIndex:idx])
    {
        vec.push_back(static_cast<tr_file_index_t>(idx));
    }
    tr_torrentSetFilePriorities(tor, vec.data(), vec.size(), static_cast<tr_priority_t>(priority));
}

- (BOOL)setTrackerList:(NSString*)trackerList forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr;
    if (tor == nullptr)
    {
        return NO;
    }

    return tr_torrentSetTrackerList(tor, trackerList.UTF8String) ? YES : NO;
}

// MARK: - Per-Torrent Options

- (void)setDownloadLimitKBps:(NSUInteger)kbps enabled:(BOOL)enabled forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentSetSpeedLimit_KBps(tor, tr_direction::Down, static_cast<size_t>(kbps));
        tr_torrentUseSpeedLimit(tor, tr_direction::Down, enabled ? true : false);
    }
}

- (void)setUploadLimitKBps:(NSUInteger)kbps enabled:(BOOL)enabled forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentSetSpeedLimit_KBps(tor, tr_direction::Up, static_cast<size_t>(kbps));
        tr_torrentUseSpeedLimit(tor, tr_direction::Up, enabled ? true : false);
    }
}

- (void)setUsesSessionLimits:(BOOL)uses forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentUseSessionLimits(tor, uses ? true : false);
    }
}

- (void)setRatioMode:(TRRatioMode)mode limit:(double)limit forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentSetRatioMode(tor, static_cast<tr_ratiolimit>(mode));
        tr_torrentSetRatioLimit(tor, limit);
    }
}

- (void)setIdleMode:(TRIdleMode)mode minutes:(NSUInteger)minutes forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentSetIdleMode(tor, static_cast<tr_idlelimit>(mode));
        tr_torrentSetIdleLimit(tor, static_cast<uint16_t>(std::min<NSUInteger>(minutes, UINT16_MAX)));
    }
}

- (void)setPeerLimit:(NSUInteger)limit forTorrent:(NSInteger)torrentId
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (auto* tor = _session ? tr_torrentFindFromId(_session, static_cast<tr_torrent_id_t>(torrentId)) : nullptr)
    {
        tr_torrentSetPeerLimit(tor, static_cast<uint16_t>(std::min<NSUInteger>(limit, UINT16_MAX)));
    }
}

// MARK: - Session Settings

- (TRSessionSettingsSnapshot*)sessionSettings
{
    auto const lock = std::lock_guard{ _sessionMutex };
    TRSessionSettingsSnapshot* s = [[TRSessionSettingsSnapshot alloc] init];
    if (_session == nullptr)
    {
        s.downloadDir = _defaultDownloadDir;
        s.incompleteDir = [_defaultDownloadDir stringByAppendingPathComponent:@".incomplete"];
        s.blocklistURL = @"";
        s.rpcUsername = @"";
        s.rpcPassword = @"";
        s.rpcWhitelist = @"127.0.0.1,::1";
        return s;
    }

    s.downloadDir = TRNSStringFromStd(tr_sessionGetDownloadDir(_session));
    s.incompleteDir = TRNSStringFromStd(tr_sessionGetIncompleteDir(_session));
    s.incompleteDirEnabled = tr_sessionIsIncompleteDirEnabled(_session) ? YES : NO;
    s.renamePartialFiles = tr_sessionIsIncompleteFileNamingEnabled(_session) ? YES : NO;
    s.startAddedTorrents = !tr_sessionGetPaused(_session) ? YES : NO;

    auto const rawSettings = tr_sessionGetSettings(_session);
    if (auto const* map = rawSettings.get_if<tr_variant::Map>())
    {
        s.verifyOnCompletion = map->value_if<bool>(TR_KEY_torrent_complete_verify_enabled).value_or(false) ? YES : NO;
        s.defaultTrackers = TRNSStringFromStd(map->value_if<std::string_view>(TR_KEY_default_trackers).value_or(""));
    }
    else
    {
        s.verifyOnCompletion = NO;
        s.defaultTrackers = @"";
    }

    s.downloadSpeedLimited = tr_sessionIsSpeedLimited(_session, tr_direction::Down) ? YES : NO;
    s.downloadSpeedLimitKBps = tr_sessionGetSpeedLimit_KBps(_session, tr_direction::Down);
    s.uploadSpeedLimited = tr_sessionIsSpeedLimited(_session, tr_direction::Up) ? YES : NO;
    s.uploadSpeedLimitKBps = tr_sessionGetSpeedLimit_KBps(_session, tr_direction::Up);

    s.altSpeedEnabled = tr_sessionUsesAltSpeed(_session) ? YES : NO;
    s.altSpeedDownKBps = tr_sessionGetAltSpeed_KBps(_session, tr_direction::Down);
    s.altSpeedUpKBps = tr_sessionGetAltSpeed_KBps(_session, tr_direction::Up);
    s.altSpeedTimeEnabled = tr_sessionUsesAltSpeedTime(_session) ? YES : NO;
    s.altSpeedTimeBeginMinutes = tr_sessionGetAltSpeedBegin(_session);
    s.altSpeedTimeEndMinutes = tr_sessionGetAltSpeedEnd(_session);
    s.altSpeedTimeDayMask = static_cast<NSUInteger>(tr_sessionGetAltSpeedDay(_session));

    s.ratioLimited = tr_sessionIsRatioLimited(_session) ? YES : NO;
    s.ratioLimit = tr_sessionGetRatioLimit(_session);
    s.idleLimited = tr_sessionIsIdleLimited(_session) ? YES : NO;
    s.idleLimitMinutes = tr_sessionGetIdleLimit(_session);

    s.downloadQueueEnabled = tr_sessionGetQueueEnabled(_session, tr_direction::Down) ? YES : NO;
    s.downloadQueueSize = tr_sessionGetQueueSize(_session, tr_direction::Down);
    s.seedQueueEnabled = tr_sessionGetQueueEnabled(_session, tr_direction::Up) ? YES : NO;
    s.seedQueueSize = tr_sessionGetQueueSize(_session, tr_direction::Up);
    s.queueStalledEnabled = tr_sessionGetQueueStalledEnabled(_session) ? YES : NO;
    s.queueStalledMinutes = tr_sessionGetQueueStalledMinutes(_session);

    s.peerPort = tr_sessionGetPeerPort(_session);
    s.peerPortRandomOnStart = tr_sessionGetPeerPortRandomOnStart(_session) ? YES : NO;
    s.portForwardingEnabled = tr_sessionIsPortForwardingEnabled(_session) ? YES : NO;
    s.encryptionMode = static_cast<TREncryptionMode>(tr_sessionGetEncryption(_session));
    s.peerLimitGlobal = tr_sessionGetPeerLimit(_session);
    s.peerLimitPerTorrent = tr_sessionGetPeerLimitPerTorrent(_session);
    s.dhtEnabled = tr_sessionIsDHTEnabled(_session) ? YES : NO;
    s.pexEnabled = tr_sessionIsPexEnabled(_session) ? YES : NO;
    s.lpdEnabled = tr_sessionIsLPDEnabled(_session) ? YES : NO;
    s.utpEnabled = tr_sessionIsUTPEnabled(_session) ? YES : NO;

    s.blocklistEnabled = tr_blocklistIsEnabled(_session) ? YES : NO;
    s.blocklistURL = TRNSStringFromStd(tr_blocklistGetURL(_session));
    s.blocklistRuleCount = tr_blocklistGetRuleCount(_session);

    s.rpcEnabled = tr_sessionIsRPCEnabled(_session) ? YES : NO;
    s.rpcPort = tr_sessionGetRPCPort(_session);
    s.rpcAuthEnabled = tr_sessionIsRPCPasswordEnabled(_session) ? YES : NO;
    s.rpcUsername = TRNSStringFromStd(tr_sessionGetRPCUsername(_session));
    s.rpcPassword = @""; // Write-only for security; salted hash stored internally
    s.rpcWhitelistEnabled = tr_sessionGetRPCWhitelistEnabled(_session) ? YES : NO;
    s.rpcWhitelist = TRNSStringFromStd(tr_sessionGetRPCWhitelist(_session));

    return s;
}

- (void)applySessionSettings:(TRSessionSettingsSnapshot*)s
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return;
    }

    if (s.downloadDir.length > 0)
    {
        tr_sessionSetDownloadDir(_session, s.downloadDir.UTF8String);
    }
    if (s.incompleteDir.length > 0)
    {
        tr_sessionSetIncompleteDir(_session, s.incompleteDir.UTF8String);
    }
    tr_sessionSetIncompleteDirEnabled(_session, s.incompleteDirEnabled ? true : false);
    tr_sessionSetIncompleteFileNamingEnabled(_session, s.renamePartialFiles ? true : false);
    tr_sessionSetPaused(_session, s.startAddedTorrents ? false : true);
    tr_sessionSetCompleteVerifyEnabled(_session, s.verifyOnCompletion ? true : false);
    if (s.defaultTrackers != nil)
    {
        tr_sessionSetDefaultTrackers(_session, s.defaultTrackers.UTF8String);
    }

    tr_sessionLimitSpeed(_session, tr_direction::Down, s.downloadSpeedLimited ? true : false);
    tr_sessionSetSpeedLimit_KBps(_session, tr_direction::Down, static_cast<size_t>(s.downloadSpeedLimitKBps));
    tr_sessionLimitSpeed(_session, tr_direction::Up, s.uploadSpeedLimited ? true : false);
    tr_sessionSetSpeedLimit_KBps(_session, tr_direction::Up, static_cast<size_t>(s.uploadSpeedLimitKBps));

    tr_sessionUseAltSpeed(_session, s.altSpeedEnabled ? true : false);
    tr_sessionSetAltSpeed_KBps(_session, tr_direction::Down, static_cast<size_t>(s.altSpeedDownKBps));
    tr_sessionSetAltSpeed_KBps(_session, tr_direction::Up, static_cast<size_t>(s.altSpeedUpKBps));
    tr_sessionUseAltSpeedTime(_session, s.altSpeedTimeEnabled ? true : false);
    tr_sessionSetAltSpeedBegin(_session, static_cast<size_t>(s.altSpeedTimeBeginMinutes));
    tr_sessionSetAltSpeedEnd(_session, static_cast<size_t>(s.altSpeedTimeEndMinutes));
    tr_sessionSetAltSpeedDay(_session, static_cast<tr_sched_day>(s.altSpeedTimeDayMask));

    tr_sessionSetRatioLimited(_session, s.ratioLimited ? true : false);
    tr_sessionSetRatioLimit(_session, s.ratioLimit);
    tr_sessionSetIdleLimited(_session, s.idleLimited ? true : false);
    tr_sessionSetIdleLimit(_session, static_cast<uint16_t>(std::min<NSUInteger>(s.idleLimitMinutes, UINT16_MAX)));

    tr_sessionSetQueueEnabled(_session, tr_direction::Down, s.downloadQueueEnabled ? true : false);
    tr_sessionSetQueueSize(_session, tr_direction::Down, static_cast<size_t>(s.downloadQueueSize));
    tr_sessionSetQueueEnabled(_session, tr_direction::Up, s.seedQueueEnabled ? true : false);
    tr_sessionSetQueueSize(_session, tr_direction::Up, static_cast<size_t>(s.seedQueueSize));
    tr_sessionSetQueueStalledEnabled(_session, s.queueStalledEnabled ? true : false);
    tr_sessionSetQueueStalledMinutes(_session, static_cast<size_t>(s.queueStalledMinutes));

    if (s.peerPort > 0)
    {
        tr_sessionSetPeerPort(_session, s.peerPort);
    }
    tr_sessionSetPeerPortRandomOnStart(_session, s.peerPortRandomOnStart ? true : false);
    tr_sessionSetPortForwardingEnabled(_session, s.portForwardingEnabled ? true : false);
    tr_sessionSetEncryption(_session, static_cast<tr_encryption_mode>(s.encryptionMode));
    tr_sessionSetPeerLimit(_session, static_cast<uint16_t>(std::min<NSUInteger>(s.peerLimitGlobal, UINT16_MAX)));
    tr_sessionSetPeerLimitPerTorrent(_session, static_cast<uint16_t>(std::min<NSUInteger>(s.peerLimitPerTorrent, UINT16_MAX)));
    tr_sessionSetDHTEnabled(_session, s.dhtEnabled ? true : false);
    tr_sessionSetPexEnabled(_session, s.pexEnabled ? true : false);
    tr_sessionSetLPDEnabled(_session, s.lpdEnabled ? true : false);
    tr_sessionSetUTPEnabled(_session, s.utpEnabled ? true : false);

    tr_blocklistSetEnabled(_session, s.blocklistEnabled ? true : false);
    if (s.blocklistURL != nil)
    {
        tr_blocklistSetURL(_session, s.blocklistURL.UTF8String);
    }

    tr_sessionSetRPCEnabled(_session, s.rpcEnabled ? true : false);
    if (s.rpcPort > 0)
    {
        tr_sessionSetRPCPort(_session, s.rpcPort);
    }
    tr_sessionSetRPCPasswordEnabled(_session, s.rpcAuthEnabled ? true : false);
    if (s.rpcUsername != nil)
    {
        tr_sessionSetRPCUsername(_session, s.rpcUsername.UTF8String);
    }
    if (s.rpcPassword.length > 0)
    {
        tr_sessionSetRPCPassword(_session, s.rpcPassword.UTF8String);
    }
    tr_sessionSetRPCWhitelistEnabled(_session, s.rpcWhitelistEnabled ? true : false);
    if (s.rpcWhitelist != nil)
    {
        tr_sessionSetRPCWhitelist(_session, s.rpcWhitelist.UTF8String);
    }

    auto saved = tr_sessionGetSettings(_session);
    tr_sessionSaveSettings(_session, _configDir.UTF8String, saved);
}

- (void)setAltSpeedEnabled:(BOOL)enabled
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session != nullptr)
    {
        tr_sessionUseAltSpeed(_session, enabled ? true : false);
    }
}

- (uint16_t)randomizePeerPort
{
    auto const lock = std::lock_guard{ _sessionMutex };
    return _session != nullptr ? tr_sessionSetPeerPortRandom(_session) : 51413;
}

- (TRPortForwardingState)portForwardingState
{
    auto const lock = std::lock_guard{ _sessionMutex };
    return _session != nullptr ? static_cast<TRPortForwardingState>(tr_sessionGetPortForwarding(_session)) : TRPortForwardingStateUnmapped;
}

- (double)rawDownloadSpeedKBps
{
    auto const lock = std::lock_guard{ _sessionMutex };
    return _session != nullptr ? tr_sessionGetRawSpeed_KBps(_session, tr_direction::Down) : 0.0;
}

- (double)rawUploadSpeedKBps
{
    auto const lock = std::lock_guard{ _sessionMutex };
    return _session != nullptr ? tr_sessionGetRawSpeed_KBps(_session, tr_direction::Up) : 0.0;
}

- (NSInteger)importBlocklistFromFile:(NSString*)filePath
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return -1;
    }

    auto const count = tr_blocklistSetContent(_session, filePath.UTF8String);
    return count ? static_cast<NSInteger>(*count) : -1;
}

// MARK: - Stats & Logs

- (TRSessionStatsSnapshot*)snapshotFromStats:(tr_session_stats const&)st
{
    TRSessionStatsSnapshot* snap = [[TRSessionStatsSnapshot alloc] init];
    snap.ratio = st.ratio;
    snap.uploadedBytes = st.uploadedBytes;
    snap.downloadedBytes = st.downloadedBytes;
    snap.filesAdded = st.filesAdded;
    snap.sessionCount = st.sessionCount;
    snap.secondsActive = static_cast<NSInteger>(st.secondsActive);
    return snap;
}

- (TRSessionStatsSnapshot*)sessionStats
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return [[TRSessionStatsSnapshot alloc] init];
    }
    return [self snapshotFromStats:tr_sessionGetStats(_session)];
}

- (TRSessionStatsSnapshot*)cumulativeStats
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session == nullptr)
    {
        return [[TRSessionStatsSnapshot alloc] init];
    }
    return [self snapshotFromStats:tr_sessionGetCumulativeStats(_session)];
}

- (void)resetStats
{
    auto const lock = std::lock_guard{ _sessionMutex };
    if (_session != nullptr)
    {
        tr_sessionClearStats(_session);
    }
}

- (void)setLogLevel:(TRLogLevel)level
{
    tr_logSetLevel(static_cast<tr_log_level>(level));
}

- (NSArray<TRLogEntrySnapshot*>*)drainLogMessages
{
    auto const msgs = tr_logGetQueue();
    if (msgs.empty())
    {
        return @[];
    }

    NSMutableArray<TRLogEntrySnapshot*>* out = [NSMutableArray arrayWithCapacity:msgs.size()];
    for (auto const& m : msgs)
    {
        TRLogEntrySnapshot* entry = [[TRLogEntrySnapshot alloc] init];
        entry.level = static_cast<TRLogLevel>(m.level);
        auto const secs = std::chrono::duration_cast<std::chrono::duration<double>>(m.when.time_since_epoch()).count();
        entry.timestamp = [NSDate dateWithTimeIntervalSince1970:secs];
        entry.name = TRNSStringFromStd(m.name);
        entry.message = TRNSStringFromStd(m.message);
        [out addObject:entry];
    }
    return out;
}

@end
