// This file Copyright © Transmission authors and contributors.
// It may be used under the MIT (SPDX: MIT) license.
// License text can be found in the licenses/ folder.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, TRTorrentActivity) {
    TRTorrentActivityStopped = 0,
    TRTorrentActivityCheckWait = 1,
    TRTorrentActivityCheck = 2,
    TRTorrentActivityDownloadWait = 3,
    TRTorrentActivityDownload = 4,
    TRTorrentActivitySeedWait = 5,
    TRTorrentActivitySeed = 6
};

typedef NS_ENUM(NSInteger, TRTorrentErrorType) {
    TRTorrentErrorTypeNone = 0,
    TRTorrentErrorTypeTrackerWarning = 1,
    TRTorrentErrorTypeTrackerError = 2,
    TRTorrentErrorTypeLocalError = 3
};

typedef NS_ENUM(NSInteger, TRPriority) { TRPriorityLow = -1, TRPriorityNormal = 0, TRPriorityHigh = 1 };

typedef NS_ENUM(NSInteger, TRRatioMode) { TRRatioModeGlobal = 0, TRRatioModeSingle = 1, TRRatioModeUnlimited = 2 };

typedef NS_ENUM(NSInteger, TRIdleMode) { TRIdleModeGlobal = 0, TRIdleModeSingle = 1, TRIdleModeUnlimited = 2 };

typedef NS_ENUM(NSInteger, TREncryptionMode) {
    TREncryptionModeClearPreferred = 0,
    TREncryptionModePreferred = 1,
    TREncryptionModeRequired = 2
};

typedef NS_ENUM(NSInteger, TRPortForwardingState) {
    TRPortForwardingStateError = 0,
    TRPortForwardingStateUnmapped = 1,
    TRPortForwardingStateUnmapping = 2,
    TRPortForwardingStateMapping = 3,
    TRPortForwardingStateMapped = 4
};

typedef NS_ENUM(NSInteger, TRTrackerState) {
    TRTrackerStateInactive = 0,
    TRTrackerStateWaiting = 1,
    TRTrackerStateQueued = 2,
    TRTrackerStateActive = 3
};

typedef NS_ENUM(NSInteger, TRLogLevel) {
    TRLogLevelOff = 0,
    TRLogLevelCritical = 1,
    TRLogLevelError = 2,
    TRLogLevelWarn = 3,
    TRLogLevelInfo = 4,
    TRLogLevelDebug = 5,
    TRLogLevelTrace = 6
};

typedef NS_ENUM(NSInteger, TRCompleteness) { TRCompletenessLeech = 0, TRCompletenessSeed = 1, TRCompletenessPartialSeed = 2 };

@interface TRTorrentSnapshot : NSObject
@property(nonatomic, readonly) NSInteger torrentId;
@property(nonatomic, copy, readonly) NSString* hashString;
@property(nonatomic, copy, readonly) NSString* name;
@property(nonatomic, copy, readonly) NSString* comment;
@property(nonatomic, copy, readonly) NSString* creator;
@property(nonatomic, copy, readonly) NSString* source;
@property(nonatomic, copy, readonly) NSString* downloadDir;
@property(nonatomic, copy, readonly) NSString* currentDir;
@property(nonatomic, copy, readonly) NSString* errorString;

@property(nonatomic, readonly) TRTorrentActivity activity;
@property(nonatomic, readonly) TRTorrentErrorType errorType;
@property(nonatomic, readonly) TRPriority priority;
@property(nonatomic, readonly) BOOL isPrivate;
@property(nonatomic, readonly) BOOL isFolder;
@property(nonatomic, readonly) BOOL hasMetadata;
@property(nonatomic, readonly) BOOL isFinished;
@property(nonatomic, readonly) BOOL isStalled;
@property(nonatomic, readonly) BOOL isSequentialDownload;
@property(nonatomic, readonly) BOOL canManualAnnounce;

@property(nonatomic, readonly) uint64_t totalSize;
@property(nonatomic, readonly) uint64_t sizeWhenDone;
@property(nonatomic, readonly) uint64_t leftUntilDone;
@property(nonatomic, readonly) uint64_t desiredAvailable;
@property(nonatomic, readonly) uint64_t haveValid;
@property(nonatomic, readonly) uint64_t haveUnchecked;
@property(nonatomic, readonly) uint64_t downloadedEver;
@property(nonatomic, readonly) uint64_t uploadedEver;
@property(nonatomic, readonly) uint64_t corruptEver;
@property(nonatomic, readonly) uint32_t pieceSize;
@property(nonatomic, readonly) uint32_t pieceCount;
@property(nonatomic, readonly) NSUInteger fileCount;
@property(nonatomic, readonly) NSUInteger trackerCount;
@property(nonatomic, readonly) NSUInteger webSeedCount;

@property(nonatomic, readonly) double percentComplete;
@property(nonatomic, readonly) double percentDone;
@property(nonatomic, readonly) double metadataPercentComplete;
@property(nonatomic, readonly) double recheckProgress;
@property(nonatomic, readonly) double seedRatioPercentDone;
@property(nonatomic, readonly) double uploadRatio;

@property(nonatomic, readonly) uint64_t downloadSpeedBytesPerSec;
@property(nonatomic, readonly) uint64_t uploadSpeedBytesPerSec;

@property(nonatomic, readonly) NSInteger eta;
@property(nonatomic, readonly) NSInteger etaIdle;
@property(nonatomic, readonly) NSUInteger queuePosition;

@property(nonatomic, readonly) NSInteger peersConnected;
@property(nonatomic, readonly) NSInteger peersSendingToUs;
@property(nonatomic, readonly) NSInteger peersGettingFromUs;
@property(nonatomic, readonly) NSInteger webSeedsSendingToUs;

@property(nonatomic, readonly) NSInteger peersFromIncoming;
@property(nonatomic, readonly) NSInteger peersFromLPD;
@property(nonatomic, readonly) NSInteger peersFromTracker;
@property(nonatomic, readonly) NSInteger peersFromDHT;
@property(nonatomic, readonly) NSInteger peersFromPEX;
@property(nonatomic, readonly) NSInteger peersFromResume;
@property(nonatomic, readonly) NSInteger peersFromLTEP;

@property(nonatomic, nullable, readonly) NSDate* addedDate;
@property(nonatomic, nullable, readonly) NSDate* doneDate;
@property(nonatomic, nullable, readonly) NSDate* activityDate;
@property(nonatomic, nullable, readonly) NSDate* dateCreated;
@property(nonatomic, readonly) NSInteger secondsDownloading;
@property(nonatomic, readonly) NSInteger secondsSeeding;

// Per-torrent options
@property(nonatomic, readonly) BOOL usesDownloadLimit;
@property(nonatomic, readonly) NSUInteger downloadLimitKBps;
@property(nonatomic, readonly) BOOL usesUploadLimit;
@property(nonatomic, readonly) NSUInteger uploadLimitKBps;
@property(nonatomic, readonly) BOOL usesSessionLimits;
@property(nonatomic, readonly) TRRatioMode ratioMode;
@property(nonatomic, readonly) double ratioLimit;
@property(nonatomic, readonly) TRIdleMode idleMode;
@property(nonatomic, readonly) NSUInteger idleLimitMinutes;
@property(nonatomic, readonly) NSUInteger peerLimit;
@property(nonatomic, copy, readonly) NSArray<NSString*>* trackerHosts;
@end

@interface TRFileSnapshot : NSObject
@property(nonatomic, readonly) NSUInteger index;
@property(nonatomic, copy, readonly) NSString* name;
@property(nonatomic, readonly) uint64_t length;
@property(nonatomic, readonly) uint64_t have;
@property(nonatomic, readonly) double progress;
@property(nonatomic, readonly) TRPriority priority;
@property(nonatomic, readonly) BOOL wanted;
@end

@interface TRTrackerSnapshot : NSObject
@property(nonatomic, readonly) uint32_t trackerId;
@property(nonatomic, readonly) NSUInteger tier;
@property(nonatomic, copy, readonly) NSString* announceURL;
@property(nonatomic, copy, readonly) NSString* scrapeURL;
@property(nonatomic, copy, readonly) NSString* hostAndPort;
@property(nonatomic, copy, readonly) NSString* siteName;
@property(nonatomic, copy, readonly) NSString* lastAnnounceResult;
@property(nonatomic, copy, readonly) NSString* lastScrapeResult;
@property(nonatomic, readonly) TRTrackerState announceState;
@property(nonatomic, readonly) TRTrackerState scrapeState;
@property(nonatomic, readonly) BOOL hasAnnounced;
@property(nonatomic, readonly) BOOL hasScraped;
@property(nonatomic, readonly) BOOL isBackup;
@property(nonatomic, readonly) BOOL lastAnnounceSucceeded;
@property(nonatomic, readonly) BOOL lastAnnounceTimedOut;
@property(nonatomic, readonly) BOOL lastScrapeSucceeded;
@property(nonatomic, readonly) NSInteger seederCount;
@property(nonatomic, readonly) NSInteger leecherCount;
@property(nonatomic, readonly) NSInteger downloadCount;
@property(nonatomic, readonly) NSUInteger lastAnnouncePeerCount;
@property(nonatomic, nullable, readonly) NSDate* lastAnnounceTime;
@property(nonatomic, nullable, readonly) NSDate* nextAnnounceTime;
@property(nonatomic, nullable, readonly) NSDate* lastScrapeTime;
@end

@interface TRPeerSnapshot : NSObject
@property(nonatomic, copy, readonly) NSString* address;
@property(nonatomic, readonly) uint16_t port;
@property(nonatomic, copy, readonly) NSString* clientName;
@property(nonatomic, copy, readonly) NSString* flagString;
@property(nonatomic, readonly) double progress;
@property(nonatomic, readonly) uint64_t rateToClientBytesPerSec;
@property(nonatomic, readonly) uint64_t rateToPeerBytesPerSec;
@property(nonatomic, readonly) BOOL isEncrypted;
@property(nonatomic, readonly) BOOL isUTP;
@property(nonatomic, readonly) BOOL isIncoming;
@property(nonatomic, readonly) BOOL isSeed;
@property(nonatomic, readonly) BOOL isDownloadingFrom;
@property(nonatomic, readonly) BOOL isUploadingTo;
@end

@interface TRWebSeedSnapshot : NSObject
@property(nonatomic, copy, readonly) NSString* url;
@property(nonatomic, readonly) BOOL isDownloading;
@property(nonatomic, readonly) uint64_t downloadBytesPerSec;
@end

@interface TRMetainfoFilePreview : NSObject
@property(nonatomic, readonly) NSUInteger index;
@property(nonatomic, copy, readonly) NSString* path;
@property(nonatomic, readonly) uint64_t length;
@end

@interface TRMetainfoPreview : NSObject
@property(nonatomic, copy, readonly) NSString* name;
@property(nonatomic, copy, readonly) NSString* hashString;
@property(nonatomic, copy, readonly) NSString* comment;
@property(nonatomic, copy, readonly) NSString* creator;
@property(nonatomic, readonly) uint64_t totalSize;
@property(nonatomic, readonly) uint32_t pieceSize;
@property(nonatomic, readonly) uint32_t pieceCount;
@property(nonatomic, readonly) BOOL isPrivate;
@property(nonatomic, readonly) BOOL isMagnet;
@property(nonatomic, copy, readonly) NSArray<TRMetainfoFilePreview*>* files;
@property(nonatomic, copy, readonly) NSArray<NSString*>* trackers;
@end

@interface TRSessionStatsSnapshot : NSObject
@property(nonatomic, readonly) double ratio;
@property(nonatomic, readonly) uint64_t uploadedBytes;
@property(nonatomic, readonly) uint64_t downloadedBytes;
@property(nonatomic, readonly) uint64_t filesAdded;
@property(nonatomic, readonly) uint64_t sessionCount;
@property(nonatomic, readonly) NSInteger secondsActive;
@end

@interface TRLogEntrySnapshot : NSObject
@property(nonatomic, readonly) TRLogLevel level;
@property(nonatomic, readonly) NSDate* timestamp;
@property(nonatomic, copy, readonly) NSString* name;
@property(nonatomic, copy, readonly) NSString* message;
@end

@interface TRSessionSettingsSnapshot : NSObject
@property(nonatomic, copy) NSString* downloadDir;
@property(nonatomic, copy) NSString* incompleteDir;
@property(nonatomic) BOOL incompleteDirEnabled;
@property(nonatomic) BOOL renamePartialFiles;
@property(nonatomic) BOOL startAddedTorrents;
@property(nonatomic) BOOL verifyOnCompletion;
@property(nonatomic, copy) NSString* defaultTrackers;

@property(nonatomic) BOOL downloadSpeedLimited;
@property(nonatomic) NSUInteger downloadSpeedLimitKBps;
@property(nonatomic) BOOL uploadSpeedLimited;
@property(nonatomic) NSUInteger uploadSpeedLimitKBps;

@property(nonatomic) BOOL altSpeedEnabled;
@property(nonatomic) NSUInteger altSpeedDownKBps;
@property(nonatomic) NSUInteger altSpeedUpKBps;
@property(nonatomic) BOOL altSpeedTimeEnabled;
@property(nonatomic) NSUInteger altSpeedTimeBeginMinutes;
@property(nonatomic) NSUInteger altSpeedTimeEndMinutes;
@property(nonatomic) NSUInteger altSpeedTimeDayMask;

@property(nonatomic) BOOL ratioLimited;
@property(nonatomic) double ratioLimit;
@property(nonatomic) BOOL idleLimited;
@property(nonatomic) NSUInteger idleLimitMinutes;

@property(nonatomic) BOOL downloadQueueEnabled;
@property(nonatomic) NSUInteger downloadQueueSize;
@property(nonatomic) BOOL seedQueueEnabled;
@property(nonatomic) NSUInteger seedQueueSize;
@property(nonatomic) BOOL queueStalledEnabled;
@property(nonatomic) NSUInteger queueStalledMinutes;

@property(nonatomic) uint16_t peerPort;
@property(nonatomic) BOOL peerPortRandomOnStart;
@property(nonatomic) BOOL portForwardingEnabled;
@property(nonatomic) TREncryptionMode encryptionMode;
@property(nonatomic) NSUInteger peerLimitGlobal;
@property(nonatomic) NSUInteger peerLimitPerTorrent;
@property(nonatomic) BOOL dhtEnabled;
@property(nonatomic) BOOL pexEnabled;
@property(nonatomic) BOOL lpdEnabled;
@property(nonatomic) BOOL utpEnabled;

@property(nonatomic) BOOL blocklistEnabled;
@property(nonatomic, copy) NSString* blocklistURL;
@property(nonatomic, readonly) NSUInteger blocklistRuleCount;

@property(nonatomic) BOOL rpcEnabled;
@property(nonatomic) uint16_t rpcPort;
@property(nonatomic) BOOL rpcAuthEnabled;
@property(nonatomic, copy) NSString* rpcUsername;
@property(nonatomic, copy) NSString* rpcPassword;
@property(nonatomic) BOOL rpcWhitelistEnabled;
@property(nonatomic, copy) NSString* rpcWhitelist;
@end

@interface TRTorrentCreatorHandle : NSObject
- (void)cancel;
@end

@interface TRSessionBridge : NSObject

@property(nonatomic, copy, readonly) NSString* configDir;
@property(nonatomic, copy, readonly) NSString* defaultDownloadDir;
@property(nonatomic, readonly) BOOL isRunning;
@property(class, nonatomic, copy, readonly) NSString* shortVersionString;
@property(class, nonatomic, copy, readonly) NSString* longVersionString;

// Callbacks (always delivered on main queue)
@property(nonatomic, copy, nullable) void (^onTorrentCompleted)(NSInteger torrentId, TRCompleteness completeness, BOOL wasRunning);
@property(nonatomic, copy, nullable) void (^onMetadataRetrieved)(NSInteger torrentId);
@property(nonatomic, copy, nullable) void (^onRatioLimitHit)(NSInteger torrentId);
@property(nonatomic, copy, nullable) void (^onIdleLimitHit)(NSInteger torrentId);
@property(nonatomic, copy, nullable) void (^onAltSpeedChanged)(BOOL active, BOOL userDriven);
@property(nonatomic, copy, nullable) void (^onRPCChanged)(void);

- (instancetype)initWithConfigDir:(NSString*)configDir downloadDir:(NSString*)downloadDir;
- (BOOL)start;
- (void)stopWithTimeout:(double)timeoutSeconds;
- (void)saveSettings;

// Inspecting before adding
+ (nullable TRMetainfoPreview*)inspectTorrentData:(NSData*)data error:(NSError* _Nullable* _Nullable)error;
+ (nullable TRMetainfoPreview*)inspectMagnetLink:(NSString*)magnet error:(NSError* _Nullable* _Nullable)error;

// Adding torrents (returns torrentId > 0 on success, -1 on failure; sets duplicateName if duplicate)
- (NSInteger)addTorrentData:(NSData*)data
                downloadDir:(nullable NSString*)downloadDir
                     paused:(BOOL)paused
                   priority:(TRPriority)priority
        unwantedFileIndexes:(nullable NSIndexSet*)unwantedFileIndexes
              duplicateName:(NSString* _Nullable* _Nullable)duplicateName
                      error:(NSError* _Nullable* _Nullable)error;

- (NSInteger)addMagnetLink:(NSString*)magnetLink
               downloadDir:(nullable NSString*)downloadDir
                    paused:(BOOL)paused
                  priority:(TRPriority)priority
             duplicateName:(NSString* _Nullable* _Nullable)duplicateName
                     error:(NSError* _Nullable* _Nullable)error;

// Creating .torrent files via upstream tr_metainfo_builder
+ (TRTorrentCreatorHandle*)createTorrentFromPath:(NSString*)sourcePath
                                      outputPath:(NSString*)outputPath
                                        trackers:(NSArray<NSArray<NSString*>*>*)trackerTiers
                                         comment:(nullable NSString*)comment
                                          source:(nullable NSString*)source
                                       pieceSize:(uint32_t)pieceSize
                                       isPrivate:(BOOL)isPrivate
                                       anonymize:(BOOL)anonymize
                                        progress:(void (^)(double progress))progressHandler
                                      completion:(void (^)(BOOL success, NSString* _Nullable errorMessage))completion;

// Snapshots
- (NSArray<TRTorrentSnapshot*>*)allTorrents;
- (nullable TRTorrentSnapshot*)torrentWithId:(NSInteger)torrentId;
- (NSArray<TRFileSnapshot*>*)filesForTorrentId:(NSInteger)torrentId;
- (NSArray<TRTrackerSnapshot*>*)trackersForTorrentId:(NSInteger)torrentId;
- (NSArray<TRPeerSnapshot*>*)peersForTorrentId:(NSInteger)torrentId;
- (NSArray<TRWebSeedSnapshot*>*)webSeedsForTorrentId:(NSInteger)torrentId;
- (NSArray<NSNumber*>*)pieceCompletenessForTorrentId:(NSInteger)torrentId cellCount:(NSInteger)cellCount;
- (NSArray<NSNumber*>*)pieceAvailabilityForTorrentId:(NSInteger)torrentId cellCount:(NSInteger)cellCount;
- (nullable NSString*)filePathForTorrentId:(NSInteger)torrentId fileIndex:(NSUInteger)fileIndex;
- (nullable NSString*)torrentFilePathForTorrentId:(NSInteger)torrentId;
- (nullable NSString*)magnetLinkForTorrentId:(NSInteger)torrentId;
- (NSString*)trackerListStringForTorrentId:(NSInteger)torrentId;

// Torrent controls
- (void)startTorrent:(NSInteger)torrentId;
- (void)startTorrentNow:(NSInteger)torrentId;
- (void)stopTorrent:(NSInteger)torrentId;
- (void)verifyTorrent:(NSInteger)torrentId;
- (void)reannounceTorrent:(NSInteger)torrentId;
- (void)removeTorrent:(NSInteger)torrentId deleteLocalData:(BOOL)deleteLocalData;
- (void)renameTorrent:(NSInteger)torrentId
              oldPath:(NSString*)oldPath
              newName:(NSString*)newName
           completion:(void (^)(BOOL success, NSString* _Nullable errorMessage))completion;
- (void)moveTorrent:(NSInteger)torrentId toDirectory:(NSString*)directory moveData:(BOOL)moveData;
- (void)setQueuePosition:(NSUInteger)position forTorrent:(NSInteger)torrentId;
- (void)setPriority:(TRPriority)priority forTorrent:(NSInteger)torrentId;
- (void)setSequentialDownload:(BOOL)enabled forTorrent:(NSInteger)torrentId;
- (void)setFileIndexes:(NSIndexSet*)indexes wanted:(BOOL)wanted forTorrent:(NSInteger)torrentId;
- (void)setFileIndexes:(NSIndexSet*)indexes priority:(TRPriority)priority forTorrent:(NSInteger)torrentId;
- (BOOL)setTrackerList:(NSString*)trackerList forTorrent:(NSInteger)torrentId;

// Per-torrent options
- (void)setDownloadLimitKBps:(NSUInteger)kbps enabled:(BOOL)enabled forTorrent:(NSInteger)torrentId;
- (void)setUploadLimitKBps:(NSUInteger)kbps enabled:(BOOL)enabled forTorrent:(NSInteger)torrentId;
- (void)setUsesSessionLimits:(BOOL)uses forTorrent:(NSInteger)torrentId;
- (void)setRatioMode:(TRRatioMode)mode limit:(double)limit forTorrent:(NSInteger)torrentId;
- (void)setIdleMode:(TRIdleMode)mode minutes:(NSUInteger)minutes forTorrent:(NSInteger)torrentId;
- (void)setPeerLimit:(NSUInteger)limit forTorrent:(NSInteger)torrentId;

// Session settings & tools
- (TRSessionSettingsSnapshot*)sessionSettings;
- (void)applySessionSettings:(TRSessionSettingsSnapshot*)settings;
- (void)setAltSpeedEnabled:(BOOL)enabled;
- (uint16_t)randomizePeerPort;
- (TRPortForwardingState)portForwardingState;
- (double)rawDownloadSpeedKBps;
- (double)rawUploadSpeedKBps;

// Blocklist
- (NSInteger)importBlocklistFromFile:(NSString*)filePath;

// Stats & Logs
- (TRSessionStatsSnapshot*)sessionStats;
- (TRSessionStatsSnapshot*)cumulativeStats;
- (void)resetStats;
- (void)setLogLevel:(TRLogLevel)level;
- (NSArray<TRLogEntrySnapshot*>*)drainLogMessages;

@end

NS_ASSUME_NONNULL_END
