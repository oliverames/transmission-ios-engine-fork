// This file Copyright © Mnemosyne LLC.
// It may be used under GPLv2 (SPDX: GPL-2.0-only), GPLv3 (SPDX: GPL-3.0-only),
// or any future license endorsed by Mnemosyne LLC.
// License text can be found in the licenses/ folder.

#import <Foundation/Foundation.h>

#include <algorithm>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <utility>

#include <fmt/format.h>

#include "libtransmission/log.h"
#include "libtransmission/web.h"

namespace
{

struct TRWebTaskState
{
    tr_web::FetchOptions options;
    tr_web::FetchResponse response;

    NSURLSessionTask* task = nil;

    // Data that arrived faster than the speed limit allows.
    // The task stays suspended until all of it has been released.
    std::string held_back;
    size_t held_back_offset = 0U;
    std::chrono::steady_clock::time_point last_release = {};
    bool is_suspended = false;
    bool is_complete = false;
    bool rejected_in_response = false;

    [[nodiscard]] size_t heldBackSize() const noexcept
    {
        return held_back.size() - held_back_offset;
    }

    [[nodiscard]] bool hasHeldBack() const noexcept
    {
        return held_back_offset < held_back.size();
    }

    void clearHeldBack() noexcept
    {
        held_back.clear();
        held_back_offset = 0U;
    }

    explicit TRWebTaskState(tr_web::FetchOptions&& options_in) : options{ std::move(options_in) }
    {
        response.user_data = options.done_func_user_data;

        if (options.range)
        {
            auto const& [first, last] = *options.range;
            if (last >= first)
            {
                response.body.reserve(static_cast<size_t>(last - first + 1U));
            }
        }
    }
};

struct TRWebCallbacks
{
    virtual ~TRWebCallbacks() = default;
    // Returns false if the task should be cancelled.
    virtual bool handleResponse(NSUInteger task_id, NSURLResponse* response) = 0;
    virtual void handleData(NSUInteger task_id, NSData* data) = 0;
    virtual void handleMetrics(NSUInteger task_id, NSURLSessionTaskMetrics* metrics) = 0;
    virtual void handleComplete(NSUInteger task_id, NSError* error) = 0;
    virtual void releaseHeldBackData(NSUInteger task_id) = 0;
};

} // namespace

@interface TRURLSessionDelegate : NSObject<NSURLSessionDataDelegate, NSURLSessionTaskDelegate>
- (instancetype)initWithCallbacks:(TRWebCallbacks*)callbacks;
- (void)detach;
- (void)releaseHeldBackData:(NSUInteger)taskIdentifier;
@end

class tr_web::Impl final : public TRWebCallbacks
{
  public:
    explicit Impl(Mediator& mediator_in) : mediator_{ mediator_in }
    {
        delegate_queue_ = [[NSOperationQueue alloc] init];
        delegate_queue_.name = @"org.transmissionbt.tr_web";
        delegate_queue_.maxConcurrentOperationCount = 1;

        NSURLSessionConfiguration* config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        config.URLCache = nil;
        config.HTTPShouldSetCookies = YES;
        config.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyAlways;
        config.HTTPMaximumConnectionsPerHost = 10;

        delegate_ = [[TRURLSessionDelegate alloc] initWithCallbacks:this];
        session_ = [NSURLSession sessionWithConfiguration:config delegate:delegate_ delegateQueue:delegate_queue_];
    }

    ~Impl() override
    {
        {
            auto const lock = std::lock_guard{ mutex_ };
            shutting_down_ = true;
            destroying_ = true;
            tasks_.clear();
        }

        [delegate_ detach];
        [session_ invalidateAndCancel];
        [delegate_queue_ waitUntilAllOperationsAreFinished];
    }

    Impl(Impl const&) = delete;
    Impl(Impl&&) = delete;
    Impl& operator=(Impl const&) = delete;
    Impl& operator=(Impl&&) = delete;

    void fetch(FetchOptions&& options)
    {
        auto state = std::make_shared<TRWebTaskState>(std::move(options));

        {
            auto const lock = std::lock_guard{ mutex_ };
            if (shutting_down_)
            {
                return;
            }
        }

        NSString* url_string = [[NSString alloc] initWithBytes:state->options.url.data() length:state->options.url.size()
                                                      encoding:NSUTF8StringEncoding];
        NSURL* url = url_string != nil ? [NSURL URLWithString:url_string] : nil;

        if (url == nil)
        {
            tr_logAddTrace(fmt::format("Invalid URL passed to tr_web: '{}'", state->options.url));
            completeWithFailure(std::move(state));
            return;
        }

        NSMutableURLRequest* request = [[NSMutableURLRequest alloc] initWithURL:url];
        request.HTTPMethod = @"GET";
        request.timeoutInterval = static_cast<NSTimeInterval>(state->options.timeout_secs.count());
        request.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;

        if (auto const ua = mediator_.userAgent(); ua && !std::empty(*ua))
        {
            NSString* ua_string = [[NSString alloc] initWithBytes:ua->data() length:ua->size() encoding:NSUTF8StringEncoding];
            if (ua_string != nil)
            {
                [request setValue:ua_string forHTTPHeaderField:@"User-Agent"];
            }
        }

        if (state->options.cookies && !std::empty(*state->options.cookies))
        {
            NSString* cookie_string = [[NSString alloc] initWithBytes:state->options.cookies->data()
                                                               length:state->options.cookies->size()
                                                             encoding:NSUTF8StringEncoding];
            if (cookie_string != nil)
            {
                [request setValue:cookie_string forHTTPHeaderField:@"Cookie"];
            }
        }

        if (state->options.range)
        {
            auto const& [first, last] = *state->options.range;
            NSString* range_header = [NSString
                stringWithFormat:@"bytes=%llu-%llu", static_cast<unsigned long long>(first), static_cast<unsigned long long>(last)];
            [request setValue:range_header forHTTPHeaderField:@"Range"];
        }

        NSURLSessionDataTask* data_task = [session_ dataTaskWithRequest:request];
        NSUInteger const task_id = data_task.taskIdentifier;
        state->task = data_task;

        {
            auto const lock = std::lock_guard{ mutex_ };
            if (shutting_down_)
            {
                [data_task cancel];
                return;
            }

            tasks_.emplace(task_id, std::move(state));
        }

        [data_task resume];
    }

    void startShutdown(std::chrono::milliseconds deadline)
    {
        bool should_cancel_now = false;

        {
            auto const lock = std::lock_guard{ mutex_ };
            shutting_down_ = true;
            should_cancel_now = deadline <= std::chrono::milliseconds::zero();
        }

        if (should_cancel_now)
        {
            cancelAllTasks();
            return;
        }

        NSURLSession* session = session_;
        auto const delay_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(deadline).count();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay_ns), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [session getAllTasksWithCompletionHandler:^(NSArray<__kindof NSURLSessionTask*>* tasks) {
                for (NSURLSessionTask* task in tasks)
                {
                    [task cancel];
                }
            }];
        });
    }

    [[nodiscard]] bool is_idle() const noexcept
    {
        auto const lock = std::lock_guard{ mutex_ };
        return std::empty(tasks_);
    }

    bool handleResponse(NSUInteger task_id, NSURLResponse* response) override
    {
        auto const state = findTask(task_id);
        if (!state)
        {
            return true;
        }

        state->response.did_connect = true;
        if ([response isKindOfClass:[NSHTTPURLResponse class]])
        {
            auto* http = static_cast<NSHTTPURLResponse*>(response);
            state->response.status = static_cast<long>(http.statusCode);
        }

        // A webserver that doesn't support partial content sends the whole
        // file, which could be larger than the memory available.
        static auto constexpr PartialContentResponseCode = 206L;
        if (state->options.range && state->response.status != PartialContentResponseCode)
        {
            state->rejected_in_response = true;
            tr_logAddWarn(
                fmt::format(
                    "Couldn't fetch '{}': expected HTTP response code {}, got {}",
                    state->options.url,
                    PartialContentResponseCode,
                    state->response.status));
            return false;
        }

        return true;
    }

    void handleData(NSUInteger task_id, NSData* data) override
    {
        auto const state = findTask(task_id);
        if (!state || data.length == 0)
        {
            return;
        }

        auto const* const bytes = static_cast<char const*>(data.bytes);
        auto const n_bytes = static_cast<size_t>(data.length);

        if (!state->options.speed_limit_tag)
        {
            addData(*state, bytes, n_bytes);
            return;
        }

        state->held_back.append(bytes, n_bytes);

        // If a release is already scheduled, then wait for it.
        if (!state->is_suspended)
        {
            state->last_release = std::chrono::steady_clock::now();
            releaseAllowedData(task_id, *state);
        }
    }

    void releaseHeldBackData(NSUInteger task_id) override
    {
        auto const state = findTask(task_id);
        if (!state)
        {
            return;
        }

        releaseAllowedData(task_id, *state);

        if (state->is_complete && !state->hasHeldBack())
        {
            finish(task_id);
        }
    }

    void handleMetrics(NSUInteger task_id, NSURLSessionTaskMetrics* metrics) override
    {
        auto const state = findTask(task_id);
        if (!state)
        {
            return;
        }

        NSURLSessionTaskTransactionMetrics* tx = metrics.transactionMetrics.lastObject;
        if (tx.remoteAddress != nil && tx.remoteAddress.length > 0)
        {
            char const* utf8 = tx.remoteAddress.UTF8String;
            if (utf8 != nullptr)
            {
                state->response.primary_ip = utf8;
            }
        }
    }

    void handleComplete(NSUInteger task_id, NSError* error) override
    {
        auto const state = findTask(task_id);
        if (!state)
        {
            return;
        }

        if (error != nil)
        {
            if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorTimedOut)
            {
                state->response.did_timeout = true;
            }

            // A mid-transfer drop after 2xx headers must not be reported as a successful truncated response.
            if (!state->rejected_in_response && state->response.status >= 200L && state->response.status < 300L)
            {
                state->response.status = state->response.did_timeout ? 408L : 0L;
                state->response.body.clear();
            }

            state->clearHeldBack();
        }

        state->is_complete = true;

        if (!state->hasHeldBack())
        {
            finish(task_id);
        }
    }

  private:
    // How long to wait for more bandwidth. Matches the engine's bandwidth period.
    static auto constexpr BandwidthPause = std::chrono::milliseconds{ 500 };

    static void addData(TRWebTaskState& state, char const* bytes, size_t n_bytes)
    {
        state.response.body.append(bytes, n_bytes);

        if (state.options.on_data_received)
        {
            state.options.on_data_received(n_bytes);
        }
    }

    // Accepts as much of the held-back data as the speed limit allows.
    // If any is left, suspends the task and tries again after a pause.
    void releaseAllowedData(NSUInteger task_id, TRWebTaskState& state)
    {
        auto const now = std::chrono::steady_clock::now();
        auto const remaining = state.heldBackSize();
        auto const n_allowed = std::min(
            mediator_.clamp(*state.options.speed_limit_tag, remaining),
            remaining);

        if (n_allowed > 0U)
        {
            addData(state, std::data(state.held_back) + state.held_back_offset, n_allowed);
            state.held_back_offset += n_allowed;
            if (!state.hasHeldBack())
            {
                state.clearHeldBack();
            }
            state.last_release = now;
        }

        if (!state.hasHeldBack())
        {
            if (state.is_suspended)
            {
                state.is_suspended = false;
                [state.task resume];
            }
            return;
        }

        // Nothing is allowed after a torrent is removed, so don't wait forever.
        auto const shutting_down = isShuttingDown();
        if (shutting_down || now - state.last_release >= state.options.timeout_secs)
        {
            state.response.did_timeout = !shutting_down;
            state.response.status = shutting_down ? 0L : 408L;
            state.response.body.clear();
            state.clearHeldBack();
            [state.task cancel];
            return;
        }

        if (!state.is_suspended)
        {
            state.is_suspended = true;
            [state.task suspend];
        }

        TRURLSessionDelegate* delegate = delegate_;
        NSOperationQueue* queue = delegate_queue_;
        auto const delay_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(BandwidthPause).count();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay_ns), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [queue addOperationWithBlock:^{
                [delegate releaseHeldBackData:task_id];
            }];
        });
    }

    void finish(NSUInteger task_id)
    {
        std::shared_ptr<TRWebTaskState> state;

        {
            auto const lock = std::lock_guard{ mutex_ };
            if (destroying_)
            {
                return;
            }

            if (auto it = tasks_.find(task_id); it != std::end(tasks_))
            {
                state = std::move(it->second);
                tasks_.erase(it);
            }
        }

        if (state && state->options.done_func)
        {
            auto done_func = std::move(state->options.done_func);
            mediator_.run(std::move(done_func), std::move(state->response));
        }
    }

    [[nodiscard]] bool isShuttingDown() const
    {
        auto const lock = std::lock_guard{ mutex_ };
        return shutting_down_;
    }

    [[nodiscard]] std::shared_ptr<TRWebTaskState> findTask(NSUInteger task_id) const
    {
        auto const lock = std::lock_guard{ mutex_ };
        if (destroying_)
        {
            return {};
        }

        if (auto const it = tasks_.find(task_id); it != std::end(tasks_))
        {
            return it->second;
        }

        return {};
    }

    void completeWithFailure(std::shared_ptr<TRWebTaskState> state)
    {
        if (!state || !state->options.done_func)
        {
            return;
        }

        {
            auto const lock = std::lock_guard{ mutex_ };
            if (destroying_)
            {
                return;
            }
        }

        auto done_func = std::move(state->options.done_func);
        mediator_.run(std::move(done_func), std::move(state->response));
    }

    void cancelAllTasks()
    {
        [session_ getAllTasksWithCompletionHandler:^(NSArray<__kindof NSURLSessionTask*>* tasks) {
            for (NSURLSessionTask* task in tasks)
            {
                [task cancel];
            }
        }];
    }

    Mediator& mediator_;
    NSOperationQueue* delegate_queue_ = nil;
    TRURLSessionDelegate* delegate_ = nil;
    NSURLSession* session_ = nil;

    mutable std::mutex mutex_;
    bool shutting_down_ = false;
    bool destroying_ = false;
    std::unordered_map<NSUInteger, std::shared_ptr<TRWebTaskState>> tasks_;
};

@implementation TRURLSessionDelegate
{
    std::mutex _callbacksMutex;
    TRWebCallbacks* _callbacks;
}

- (instancetype)initWithCallbacks:(TRWebCallbacks*)callbacks
{
    if ((self = [super init]))
    {
        _callbacks = callbacks;
    }

    return self;
}

- (void)detach
{
    auto const lock = std::lock_guard{ _callbacksMutex };
    _callbacks = nullptr;
}

- (void)releaseHeldBackData:(NSUInteger)taskIdentifier
{
    auto const lock = std::lock_guard{ _callbacksMutex };
    if (_callbacks != nullptr)
    {
        _callbacks->releaseHeldBackData(taskIdentifier);
    }
}

- (void)URLSession:(NSURLSession*)session
              dataTask:(NSURLSessionDataTask*)dataTask
    didReceiveResponse:(NSURLResponse*)response
     completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler
{
    (void)session;
    auto is_wanted = true;
    {
        auto const lock = std::lock_guard{ _callbacksMutex };
        if (_callbacks != nullptr)
        {
            is_wanted = _callbacks->handleResponse(dataTask.taskIdentifier, response);
        }
    }
    completionHandler(is_wanted ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}

- (void)URLSession:(NSURLSession*)session dataTask:(NSURLSessionDataTask*)dataTask didReceiveData:(NSData*)data
{
    (void)session;
    auto const lock = std::lock_guard{ _callbacksMutex };
    if (_callbacks != nullptr)
    {
        _callbacks->handleData(dataTask.taskIdentifier, data);
    }
}

- (void)URLSession:(NSURLSession*)session
                          task:(NSURLSessionTask*)task
    didFinishCollectingMetrics:(NSURLSessionTaskMetrics*)metrics
{
    (void)session;
    auto const lock = std::lock_guard{ _callbacksMutex };
    if (_callbacks != nullptr)
    {
        _callbacks->handleMetrics(task.taskIdentifier, metrics);
    }
}

- (void)URLSession:(NSURLSession*)session task:(NSURLSessionTask*)task didCompleteWithError:(NSError*)error
{
    (void)session;
    auto const lock = std::lock_guard{ _callbacksMutex };
    if (_callbacks != nullptr)
    {
        _callbacks->handleComplete(task.taskIdentifier, error);
    }
}

@end

tr_web::tr_web(Mediator& mediator) : impl_{ std::make_unique<Impl>(mediator) }
{
}

tr_web::~tr_web() = default;

std::unique_ptr<tr_web> tr_web::create(Mediator& mediator)
{
    return std::unique_ptr<tr_web>(new tr_web(mediator));
}

void tr_web::fetch(FetchOptions&& options)
{
    impl_->fetch(std::move(options));
}

void tr_web::startShutdown(std::chrono::milliseconds deadline)
{
    impl_->startShutdown(deadline);
}

bool tr_web::is_idle() const noexcept
{
    return impl_->is_idle();
}
