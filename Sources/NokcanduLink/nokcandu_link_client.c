// SPDX-License-Identifier: GPL-3.0-only
#include "nokcandu_link_client.h"
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

enum { IDLE, WAITING, OPEN };
#define RETRY_MS 1000
#define REFUSED_RETRY_MS 10000
#define WELCOME_TIMEOUT_MS 2000
#define STREAM_BUFFER 8192

struct nkl_client {
    nkl_hello hello;
    nkl_callbacks cb;
    int state;
    int control, datagram;
    uint32_t announced;   // the roles Nokcandu was last told
    uint64_t next_try, deadline;
    uint8_t in[STREAM_BUFFER];
    size_t used;
    int held;             // a descriptor that arrived with a message not yet read in full (the welcome's)
};

int nkl_socket_path(char *out, size_t capacity) {
    const char *custom = getenv("NOKCANDU_LINK_SOCKET");
    int n = custom && *custom ? snprintf(out, capacity, "%s", custom)
                              : snprintf(out, capacity, "/tmp/nokcandu-%u/%s", (unsigned)getuid(), NKL_SOCKET_NAME);
    return n > 0 && (size_t)n < capacity ? 0 : -1;
}

nkl_client *nkl_client_create(const nkl_hello *hello, nkl_callbacks callbacks) {
    nkl_client *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    c->hello = *hello;
    c->cb = callbacks;
    c->control = c->datagram = c->held = -1;
    return c;
}

void nkl_client_set_roles(nkl_client *c, uint32_t roles);

static void header(nkl_header *h, uint16_t type, uint32_t length) {
    memset(h, 0, sizeof *h);
    h->magic = NKL_MAGIC;
    h->major = NKL_VERSION_MAJOR;
    h->minor = NKL_VERSION_MINOR;
    h->type = type;
    h->length = length;
}

static void drop(nkl_client *c, uint64_t now, uint64_t wait) {
    int was_open = c->state == OPEN;
    if (c->control >= 0) close(c->control);
    if (c->datagram >= 0) close(c->datagram);
    if (c->held >= 0) close(c->held);
    c->control = c->datagram = c->held = -1;
    c->state = IDLE;
    c->used = 0;
    c->next_try = now + wait;
    if (was_open && c->cb.session) c->cb.session(c->cb.ctx, 0, NULL);
}

void nkl_client_destroy(nkl_client *c) {
    if (!c) return;
    drop(c, 0, 0);
    free(c);
}

/// The folder must be a real directory owned by this user and closed to everyone else, or a process of another
/// user could stand in for Nokcandu.
static int private_folder(const char *path) {
    char folder[sizeof(((struct sockaddr_un *)0)->sun_path)];
    snprintf(folder, sizeof folder, "%s", path);
    char *slash = strrchr(folder, '/');
    if (!slash || slash == folder) return 0;
    *slash = 0;
    struct stat st;
    return lstat(folder, &st) == 0 && S_ISDIR(st.st_mode) && st.st_uid == getuid() && (st.st_mode & 077) == 0;
}

static int send_all(int fd, const void *data, size_t n) {
    // Hello and roles are a few dozen bytes on a fresh local socket: they go in one write or not at all.
    ssize_t w = send(fd, data, n, 0);
    return w == (ssize_t)n ? 0 : -1;
}

static void start(nkl_client *c, uint64_t now) {
    char path[sizeof(((struct sockaddr_un *)0)->sun_path)];
    if (nkl_socket_path(path, sizeof path) != 0 || (!getenv("NOKCANDU_LINK_SOCKET") && !private_folder(path))) {
        c->next_try = now + RETRY_MS;
        return;
    }
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) { c->next_try = now + RETRY_MS; return; }
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
    struct sockaddr_un a = {0};
    a.sun_family = AF_UNIX;
    memcpy(a.sun_path, path, strlen(path) + 1);
    if (connect(fd, (struct sockaddr *)&a, sizeof a) != 0) {
        close(fd);
        c->next_try = now + RETRY_MS;
        return;
    }
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
    struct { nkl_header h; nkl_hello hello; } m;
    header(&m.h, NKL_MSG_HELLO, sizeof m.hello);
    m.hello = c->hello;
    if (send_all(fd, &m, sizeof m) != 0) {
        close(fd);
        c->next_try = now + RETRY_MS;
        return;
    }
    c->announced = c->hello.roles;
    c->control = fd;
    c->state = WAITING;
    c->deadline = now + WELCOME_TIMEOUT_MS;
    c->used = 0;
}

/// Copies a payload into a zeroed structure: a shorter (older) one leaves the newer fields zero, a longer (newer)
/// one is cut to the fields this version knows.
#define READ_INTO(type, var, payload, length) \
    type var; memset(&var, 0, sizeof var); memcpy(&var, payload, (length) < sizeof var ? (length) : sizeof var)

static int valid(const nkl_header *h) {
    return h->magic == NKL_MAGIC && h->major == NKL_VERSION_MAJOR && h->length <= NKL_MAX_MESSAGE - sizeof *h;
}

/// One message from the stream socket. Returns −1 to end the session.
static int control_message(nkl_client *c, const nkl_header *h, const uint8_t *p, int *fdp, uint64_t now) {
    switch (h->type) {
    case NKL_MSG_WELCOME: {
        int fd = *fdp;
        if (c->state != WAITING || fd < 0) return -1;
        *fdp = -1;   // owned by the client from here
        READ_INTO(nkl_welcome, w, p, h->length);
        int flags = fcntl(fd, F_GETFL);
        fcntl(fd, F_SETFL, flags | O_NONBLOCK);
        int one = 1;
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
        c->datagram = fd;
        c->state = OPEN;
        if (c->cb.session) c->cb.session(c->cb.ctx, 1, &w);
        if (c->hello.roles != c->announced) {   // changed while waiting for the welcome
            uint32_t roles = c->hello.roles;
            c->hello.roles = c->announced;
            nkl_client_set_roles(c, roles);
            if (c->state != OPEN) return 1;
        }
        return 0;
    }
    case NKL_MSG_REFUSED: {
        READ_INTO(nkl_refused, r, p, h->length);
        r.text[sizeof r.text - 1] = 0;
        if (c->cb.refused) c->cb.refused(c->cb.ctx, &r);
        drop(c, now, REFUSED_RETRY_MS);
        return 1;   // already dropped
    }
    case NKL_MSG_EVENTS: {
        if (c->state != OPEN) return -1;
        uint32_t count = 0;
        if (h->length < sizeof count) return -1;
        memcpy(&count, p, sizeof count);
        if (count > NKL_MAX_EVENTS || h->length < sizeof count + count * sizeof(nkl_event)) return -1;
        for (uint32_t i = 0; i < count; i++) {
            nkl_event e;
            memcpy(&e, p + sizeof count + i * sizeof e, sizeof e);
            if (c->cb.event) c->cb.event(c->cb.ctx, &e);
        }
        return 0;
    }
    default:
        return 0;   // unknown: ignored
    }
}

static int read_control(nkl_client *c, uint64_t now) {
    for (;;) {
        union { struct cmsghdr h; char space[CMSG_SPACE(sizeof(int))]; } ctl;
        struct iovec io = { c->in + c->used, sizeof c->in - c->used };
        struct msghdr m = {0};
        m.msg_iov = &io;
        m.msg_iovlen = 1;
        m.msg_control = &ctl;
        m.msg_controllen = sizeof ctl;
        ssize_t n = recvmsg(c->control, &m, 0);
        if (n == 0) return -1;
        if (n < 0) return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR ? 0 : -1;
        int fd = -1;
        for (struct cmsghdr *h = CMSG_FIRSTHDR(&m); h; h = CMSG_NXTHDR(&m, h))
            if (h->cmsg_level == SOL_SOCKET && h->cmsg_type == SCM_RIGHTS && h->cmsg_len >= CMSG_LEN(sizeof(int)))
                memcpy(&fd, CMSG_DATA(h), sizeof fd);
        if (m.msg_flags & MSG_CTRUNC) { if (fd >= 0) close(fd); return -1; }
        // The descriptor comes with the first bytes of its message; keep it until the whole message is read.
        if (fd >= 0) { if (c->held >= 0) close(c->held); c->held = fd; }
        fd = c->held;
        c->held = -1;
        c->used += (size_t)n;
        size_t at = 0;
        while (c->used - at >= sizeof(nkl_header)) {
            nkl_header h;
            memcpy(&h, c->in + at, sizeof h);
            if (!valid(&h)) { if (fd >= 0) close(fd); return -1; }
            if (c->used - at < sizeof h + h.length) break;
            int r = control_message(c, &h, c->in + at + sizeof h, &fd, now);
            if (r != 0) { if (fd >= 0) close(fd); return r; }
            at += sizeof h + h.length;
        }
        if (fd >= 0) {
            if (c->used - at > 0) c->held = fd;   // its message is still arriving
            else close(fd);                       // a descriptor nobody asked for
        }
        memmove(c->in, c->in + at, c->used - at);
        c->used -= at;
        if (c->used == sizeof c->in) return -1;
    }
}

static void read_datagrams(nkl_client *c) {
    uint8_t buf[NKL_MAX_MESSAGE];
    for (;;) {
        ssize_t n = recv(c->datagram, buf, sizeof buf, 0);
        if (n < (ssize_t)sizeof(nkl_header)) return;
        nkl_header h;
        memcpy(&h, buf, sizeof h);
        if (!valid(&h) || sizeof h + h.length > (size_t)n) continue;
        const uint8_t *p = buf + sizeof h;
        switch (h.type) {
        case NKL_MSG_DEVICES: {
            READ_INTO(nkl_devices, d, p, h.length);
            if (d.count > NKL_MAX_SLOTS) break;
            if (c->cb.devices) c->cb.devices(c->cb.ctx, &d);
            break;
        }
        case NKL_MSG_PAD: {
            READ_INTO(nkl_pad, pad, p, h.length);
            if (pad.slot >= NKL_MAX_SLOTS) break;
            if (c->cb.pad) c->cb.pad(c->cb.ctx, &pad);
            break;
        }
        case NKL_MSG_PROFILE: {
            READ_INTO(nkl_profile, pr, p, h.length);
            pr.profile[sizeof pr.profile - 1] = 0;
            if (c->cb.profile) c->cb.profile(c->cb.ctx, &pr);
            break;
        }
        default:
            break;
        }
    }
}

int nkl_client_poll(nkl_client *c, uint64_t now_ms) {
    if (c->state == IDLE && now_ms >= c->next_try) start(c, now_ms);
    if (c->state == IDLE) return 0;
    int r = read_control(c, now_ms);
    if (r < 0) { drop(c, now_ms, RETRY_MS); return 0; }
    if (c->state == IDLE) return 0;    // refused
    if (c->state == WAITING) {
        if (now_ms >= c->deadline) drop(c, now_ms, RETRY_MS);
        return 0;
    }
    read_datagrams(c);
    return 1;
}

void nkl_client_set_roles(nkl_client *c, uint32_t roles) {
    if (c->hello.roles == roles) return;
    c->hello.roles = roles;
    if (c->state != OPEN) return;
    c->announced = roles;
    struct { nkl_header h; nkl_roles r; } m;
    header(&m.h, NKL_MSG_ROLES, sizeof m.r);
    memset(&m.r, 0, sizeof m.r);
    m.r.roles = roles;
    if (send_all(c->control, &m, sizeof m) != 0) drop(c, 0, 0);
}

int nkl_client_feedback(nkl_client *c, const nkl_feedback *f) {
    if (c->state != OPEN) return -1;
    struct { nkl_header h; nkl_feedback f; } m;
    header(&m.h, NKL_MSG_FEEDBACK, sizeof m.f);
    m.f = *f;
    return send(c->datagram, &m, sizeof m, 0) == (ssize_t)sizeof m ? 0 : -1;
}

int nkl_client_connected(const nkl_client *c) { return c->state == OPEN; }
