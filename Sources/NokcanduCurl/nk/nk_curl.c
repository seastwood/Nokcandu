// Nokcandu Streams: curl handles for Remote Play over the internet, trusting what the Mac trusts.
// SPDX-License-Identifier: GPL-3.0-only
#include "../include/nk_curl.h"

#include <curl/curl.h>

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef __APPLE__
#include <Security/Security.h>
#endif

static pthread_once_t nk_roots_once = PTHREAD_ONCE_INIT;
static char *nk_roots_pem = NULL;      // kept for the life of the process (handles point at it)
static size_t nk_roots_pem_len = 0;
static size_t nk_roots_count = 0;

static const char nk_b64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

typedef struct { char *p; size_t len, cap; bool failed; } nk_buf;

static void nk_put(nk_buf *b, const char *s, size_t n) {
    if (b->failed) return;
    if (b->len + n + 1 > b->cap) {
        size_t cap = b->cap ? b->cap : 4096;
        while (b->len + n + 1 > cap) cap *= 2;
        char *grown = realloc(b->p, cap);
        if (!grown) { b->failed = true; return; }
        b->p = grown; b->cap = cap;
    }
    memcpy(b->p + b->len, s, n);
    b->len += n;
    b->p[b->len] = 0;
}

/// One certificate (DER) as PEM, base64 in lines of 64.
static void nk_put_pem(nk_buf *b, const unsigned char *der, size_t n) {
    static const char begin[] = "-----BEGIN CERTIFICATE-----\n", end[] = "-----END CERTIFICATE-----\n";
    nk_put(b, begin, sizeof begin - 1);
    char line[65];
    size_t col = 0;
    for (size_t i = 0; i < n; i += 3) {
        unsigned v = (unsigned)der[i] << 16 | (i + 1 < n ? (unsigned)der[i + 1] << 8 : 0) | (i + 2 < n ? der[i + 2] : 0);
        char q[4] = { nk_b64[v >> 18 & 63], nk_b64[v >> 12 & 63], i + 1 < n ? nk_b64[v >> 6 & 63] : '=', i + 2 < n ? nk_b64[v & 63] : '=' };
        for (int k = 0; k < 4; k++) {
            line[col++] = q[k];
            if (col == 64) { line[col++] = '\n'; nk_put(b, line, col); col = 0; }
        }
    }
    if (col) { line[col++] = '\n'; nk_put(b, line, col); }
    nk_put(b, end, sizeof end - 1);
}

static void nk_roots_load(void) {
    nk_buf b = { 0 };
    size_t count = 0;
#ifdef __APPLE__
    // The system's trusted roots (what Safari and URLSession start from).
    CFArrayRef anchors = NULL;
    if (SecTrustCopyAnchorCertificates(&anchors) == errSecSuccess && anchors) {
        CFIndex n = CFArrayGetCount(anchors);
        for (CFIndex i = 0; i < n; i++) {
            SecCertificateRef cert = (SecCertificateRef)CFArrayGetValueAtIndex(anchors, i);
            CFDataRef der = cert ? SecCertificateCopyData(cert) : NULL;
            if (!der) continue;
            if (CFDataGetLength(der) > 0) { nk_put_pem(&b, CFDataGetBytePtr(der), (size_t)CFDataGetLength(der)); count++; }
            CFRelease(der);
        }
        CFRelease(anchors);
    }
#else
    // Elsewhere (Nokcandu's Linux test builds): the usual bundle.
    FILE *f = fopen("/etc/ssl/certs/ca-certificates.crt", "rb");
    if (f) {
        char chunk[16384];
        size_t got;
        while ((got = fread(chunk, 1, sizeof chunk, f)) > 0) nk_put(&b, chunk, got);
        fclose(f);
        for (const char *s = b.p; s && (s = strstr(s, "-----BEGIN CERTIFICATE-----")); s++) count++;
    }
#endif
    if (b.failed || !b.p) { free(b.p); return; }
    nk_roots_pem = b.p;
    nk_roots_pem_len = b.len;
    nk_roots_count = count;
}

size_t nk_curl_root_count(void) {
    pthread_once(&nk_roots_once, nk_roots_load);
    return nk_roots_count;
}

void nk_curl_configure(void *handle) {
    CURL *curl = handle;
    if (!curl) return;
    pthread_once(&nk_roots_once, nk_roots_load);
    if (nk_roots_pem) {
        struct curl_blob roots = { .data = nk_roots_pem, .len = nk_roots_pem_len, .flags = CURL_BLOB_NOCOPY };
        curl_easy_setopt(curl, CURLOPT_CAINFO_BLOB, &roots);
    }
    // TLS 1.2: Nokcandu's Mbed TLS is built without its threading layer, and TLS 1.3 goes through its PSA key
    // store, which is shared by every thread. TLS 1.2 keeps each connection's crypto to itself (PSN's servers
    // offer it).
    curl_easy_setopt(curl, CURLOPT_SSLVERSION, (long)(CURL_SSLVERSION_TLSv1_2 | CURL_SSLVERSION_MAX_TLSv1_2));
    // Encrypted only: every address chiaki-ng's PSN code uses is https:// or wss://, and a redirect can't lead
    // anywhere unencrypted. Certificates are always checked (curl's default; set again so nothing turns it off).
    curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "https,wss");
    curl_easy_setopt(curl, CURLOPT_REDIR_PROTOCOLS_STR, "https,wss");
    curl_easy_setopt(curl, CURLOPT_SSL_VERIFYPEER, 1L);
    curl_easy_setopt(curl, CURLOPT_SSL_VERIFYHOST, 2L);
    // Answers from PSN are small; nothing should take minutes to arrive.
    curl_easy_setopt(curl, CURLOPT_MAXFILESIZE_LARGE, (curl_off_t)(16 * 1024 * 1024));
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
}

void *nk_curl_easy_init(void) {
    CURL *curl = curl_easy_init();
    nk_curl_configure(curl);
    return curl;
}

bool nk_curl_ready(char *info, size_t info_size) {
    curl_version_info_data *v = curl_version_info(CURLVERSION_NOW);
    if (!v) return false;
    if (info && info_size) snprintf(info, info_size, "curl %s, %s", v->version, v->ssl_version ? v->ssl_version : "no TLS");
    bool ws = false, wss = false;
    for (const char *const *p = v->protocols; p && *p; p++) {
        if (!strcmp(*p, "ws")) ws = true;
        if (!strcmp(*p, "wss")) wss = true;
    }
    return ws && wss && v->ssl_version && strstr(v->ssl_version, "mbedTLS") != NULL;
}

static size_t nk_discard(void *data, size_t size, size_t n, void *user) { (void)data; (void)user; return size * n; }

int nk_curl_check_https(const char *url, char *error, size_t error_size) {
    if (error && error_size) error[0] = 0;
    CURL *curl = nk_curl_easy_init();
    if (!curl) { if (error) snprintf(error, error_size, "curl couldn't start"); return 3; }
    char reason[CURL_ERROR_SIZE] = { 0 };
    curl_easy_setopt(curl, CURLOPT_URL, url);
    curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, reason);
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, nk_discard);
    curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT, 10L);
    curl_easy_setopt(curl, CURLOPT_TIMEOUT, 20L);
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
    CURLcode rc = curl_easy_perform(curl);
    curl_easy_cleanup(curl);
    if (error && error_size) snprintf(error, error_size, "%s%s%s", curl_easy_strerror(rc), reason[0] ? ": " : "", reason);
    switch (rc) {
    case CURLE_OK: return 0;
    case CURLE_COULDNT_RESOLVE_HOST: case CURLE_COULDNT_CONNECT: case CURLE_OPERATION_TIMEDOUT: case CURLE_COULDNT_RESOLVE_PROXY:
        return 1;
    case CURLE_PEER_FAILED_VERIFICATION: case CURLE_SSL_CACERT_BADFILE: case CURLE_SSL_CERTPROBLEM:
        return 2;
    default: return 3;
    }
}
