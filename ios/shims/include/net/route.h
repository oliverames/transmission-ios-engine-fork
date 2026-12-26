/* Minimal XNU routing table definitions for compiling libnatpmp on iOS,
 * where the SDK omits <net/route.h> while the kernel ABI matches Darwin. */

#ifndef _TRANSMISSION_IOS_NET_ROUTE_H_
#define _TRANSMISSION_IOS_NET_ROUTE_H_

#include <sys/types.h>
#include <sys/socket.h>

#ifndef NET_RT_FLAGS
#define NET_RT_FLAGS 2
#endif

#ifndef RTF_GATEWAY
#define RTF_GATEWAY 0x2
#endif

#ifndef RTA_DST
#define RTA_DST 0x1
#endif

#ifndef RTA_GATEWAY
#define RTA_GATEWAY 0x2
#endif

#ifndef RTAX_DST
#define RTAX_DST 0
#endif

#ifndef RTAX_GATEWAY
#define RTAX_GATEWAY 1
#endif

#ifndef RTAX_MAX
#define RTAX_MAX 8
#endif

struct rt_metrics
{
    u_int32_t rmx_locks;
    u_int32_t rmx_mtu;
    u_int32_t rmx_hopcount;
    int32_t rmx_expire;
    u_int32_t rmx_recvpipe;
    u_int32_t rmx_sendpipe;
    u_int32_t rmx_ssthresh;
    u_int32_t rmx_rtt;
    u_int32_t rmx_rttvar;
    u_int32_t rmx_pksent;
    u_int32_t rmx_filler[4];
};

struct rt_msghdr
{
    u_short rtm_msglen;
    u_char rtm_version;
    u_char rtm_type;
    u_short rtm_index;
    int rtm_flags;
    int rtm_addrs;
    pid_t rtm_pid;
    int rtm_seq;
    int rtm_errno;
    int rtm_use;
    u_int32_t rtm_inits;
    struct rt_metrics rtm_rmx;
};

#endif /* _TRANSMISSION_IOS_NET_ROUTE_H_ */
