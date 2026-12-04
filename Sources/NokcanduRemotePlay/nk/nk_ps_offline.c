// Nokcandu Streams: Remote Play over the internet (through PSN) isn't built in yet. These stand in for the
// parts of chiaki-ng's hole-punching module that local sessions reference but never call (they're only used
// when a session has a PSN hole-punching session, which Nokcandu doesn't create yet).
// SPDX-License-Identifier: GPL-3.0-only
#include <netinet/in.h>
#include <arpa/inet.h>
#include <chiaki/remote/holepunch.h>
#include <string.h>

ChiakiErrorCode chiaki_aia_init(void);
ChiakiErrorCode chiaki_aia_init(void) { return CHIAKI_ERR_SUCCESS; }

CHIAKI_EXPORT uint16_t chiaki_get_ps_ctrl_port(ChiakiHolepunchSession session) { (void)session; return 9295; }
CHIAKI_EXPORT void chiaki_get_ps_selected_addr(ChiakiHolepunchSession session, char *ps_ip) { (void)session; if (ps_ip) ps_ip[0] = 0; }
CHIAKI_EXPORT ChiakiErrorCode chiaki_holepunch_session_punch_hole(ChiakiHolepunchSession session, ChiakiHolepunchPortType port_type) {
    (void)session; (void)port_type;
    return CHIAKI_ERR_INVALID_DATA;
}
CHIAKI_EXPORT void chiaki_holepunch_session_fini(ChiakiHolepunchSession session) { (void)session; }
CHIAKI_EXPORT chiaki_socket_t *chiaki_get_holepunch_sock(ChiakiHolepunchSession session, ChiakiHolepunchPortType type) { (void)session; (void)type; return NULL; }
CHIAKI_EXPORT ChiakiHolepunchRegistInfo chiaki_get_regist_info(ChiakiHolepunchSession session) {
    (void)session;
    ChiakiHolepunchRegistInfo info;
    memset(&info, 0, sizeof info);
    return info;
}
CHIAKI_EXPORT ChiakiErrorCode holepunch_session_create_offer(ChiakiHolepunchSession session) { (void)session; return CHIAKI_ERR_INVALID_DATA; }
