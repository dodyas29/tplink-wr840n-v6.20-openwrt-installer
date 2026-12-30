/*
 * Minimal HTTP client for easycwmp (raw sockets, HTTP-only, Basic/Digest auth).
 * Original EasyCwmp code Copyright (C) 2012-2015 PIVA SOFTWARE.
 */

#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>
#include <errno.h>
#include <ctype.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <sys/select.h>
#include <sys/time.h>
#include <netdb.h>
#include <arpa/inet.h>
#include <fcntl.h>

#include <libubox/uloop.h>
#include <libubox/usock.h>

#include "http.h"
#include "config.h"
#include "cwmp.h"
#include "easycwmp.h"
#include "basicauth.h"
#include "digestauth.h"
#include "md5.h"
#include "log.h"

#ifndef MSG_NOSIGNAL
#define MSG_NOSIGNAL 0
#endif

static struct http_client http_c;
static struct http_server http_s;
static char *http_redirect_url = NULL;
static char *http_cookie = NULL;

struct http_resp {
	int status;
	char *body;
	size_t body_len;
	char *location;
	char *www_auth;
};

static void http_resp_free(struct http_resp *r)
{
	free(r->body);
	free(r->location);
	free(r->www_auth);
	memset(r, 0, sizeof(*r));
}

static char *xstrdup(const char *s)
{
	return s ? strdup(s) : NULL;
}

static char *trim_ws(char *s)
{
	char *e;
	while (s && *s && isspace((unsigned char)*s)) s++;
	if (!s) return s;
	e = s + strlen(s);
	while (e > s && isspace((unsigned char)e[-1])) *--e = '\0';
	return s;
}

static char *b64_encode(const unsigned char *src, size_t len)
{
	static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
	size_t outlen = ((len + 2) / 3) * 4;
	char *out = malloc(outlen + 1);
	size_t i, j = 0;
	if (!out) return NULL;
	for (i = 0; i < len; i += 3) {
		unsigned int v = src[i] << 16;
		if (i + 1 < len) v |= src[i + 1] << 8;
		if (i + 2 < len) v |= src[i + 2];
		out[j++] = tbl[(v >> 18) & 63];
		out[j++] = tbl[(v >> 12) & 63];
		out[j++] = (i + 1 < len) ? tbl[(v >> 6) & 63] : '=';
		out[j++] = (i + 2 < len) ? tbl[v & 63] : '=';
	}
	out[j] = '\0';
	return out;
}

static void md5_hex_str(const char *s, char out[33])
{
	struct MD5Context ctx;
	unsigned char d[MD5_DIGEST_SIZE];
	int i;
	MD5Init(&ctx);
	MD5Update(&ctx, (const void *)s, strlen(s));
	MD5Final(d, &ctx);
	for (i = 0; i < 16; i++)
		snprintf(out + i * 2, 3, "%02x", d[i]);
	out[32] = '\0';
}

static int parse_url(const char *url, char **host, char **port, char **path)
{
	const char *p, *slash, *hostend, *colon;
	char *h = NULL, *pt = NULL, *pa = NULL;

	if (!url || strncasecmp(url, "http://", 7) != 0)
		return -1;
	p = url + 7;
	slash = strchr(p, '/');
	hostend = slash ? slash : p + strlen(p);
	colon = NULL;
	{
		const char *q;
		for (q = p; q < hostend; q++) {
			if (*q == ':') { colon = q; break; }
		}
	}
	if (colon) {
		h = strndup(p, colon - p);
		pt = strndup(colon + 1, hostend - (colon + 1));
	} else {
		h = strndup(p, hostend - p);
		pt = strdup("80");
	}
	if (slash)
		pa = xstrdup(slash);
	else
		pa = strdup("/");
	if (!h || !pt || !pa || !*h) {
		free(h); free(pt); free(pa);
		return -1;
	}
	*host = h; *port = pt; *path = pa;
	return 0;
}

static char *resolve_redirect(const char *base, const char *loc)
{
	char *host = NULL, *port = NULL, *path = NULL, *out = NULL;
	if (!loc || !*loc) return NULL;
	if (strncasecmp(loc, "http://", 7) == 0)
		return strdup(loc);
	if (parse_url(base, &host, &port, &path) != 0)
		return NULL;
	if (loc[0] == '/') {
		if (strcmp(port, "80") == 0)
			asprintf(&out, "http://%s%s", host, loc);
		else
			asprintf(&out, "http://%s:%s%s", host, port, loc);
	} else {
		if (strcmp(port, "80") == 0)
			asprintf(&out, "http://%s/%s", host, loc);
		else
			asprintf(&out, "http://%s:%s/%s", host, port, loc);
	}
	free(host); free(port); free(path);
	return out;
}

static int tcp_connect_timeout(const char *host, const char *port, int timeout)
{
	struct addrinfo hints, *res = NULL, *ai;
	int fd = -1;

	memset(&hints, 0, sizeof(hints));
	hints.ai_family = AF_INET;
	hints.ai_socktype = SOCK_STREAM;
	if (getaddrinfo(host, port, &hints, &res) != 0)
		return -1;

	for (ai = res; ai; ai = ai->ai_next) {
		int flags, err = 0;
		socklen_t elen = sizeof(err);
		fd_set wfds;
		struct timeval tv;
		fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
		if (fd < 0) continue;
		flags = fcntl(fd, F_GETFL, 0);
		fcntl(fd, F_SETFL, flags | O_NONBLOCK);
		if (connect(fd, ai->ai_addr, ai->ai_addrlen) == 0) {
			fcntl(fd, F_SETFL, flags);
			break;
		}
		if (errno != EINPROGRESS) {
			close(fd); fd = -1; continue;
		}
		FD_ZERO(&wfds);
		FD_SET(fd, &wfds);
		tv.tv_sec = timeout;
		tv.tv_usec = 0;
		if (select(fd + 1, NULL, &wfds, NULL, &tv) <= 0) {
			close(fd); fd = -1; continue;
		}
		if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &elen) < 0 || err != 0) {
			close(fd); fd = -1; continue;
		}
		fcntl(fd, F_SETFL, flags);
		break;
	}
	freeaddrinfo(res);
	if (fd >= 0) {
		struct timeval tv = { .tv_sec = timeout, .tv_usec = 0 };
		setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
		setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
	}
	return fd;
}

static int send_all(int fd, const char *buf, size_t len)
{
	while (len > 0) {
		ssize_t n = send(fd, buf, len, MSG_NOSIGNAL);
		if (n < 0) {
			if (errno == EINTR) continue;
			return -1;
		}
		if (n == 0) return -1;
		buf += n; len -= n;
	}
	return 0;
}

static char *read_all(int fd, size_t *outlen)
{
	size_t cap = 4096, len = 0;
	char *buf = malloc(cap + 1);
	if (!buf) return NULL;
	for (;;) {
		ssize_t n;
		if (len + 2048 > cap) {
			char *nb = realloc(buf, cap * 2 + 1);
			if (!nb) { free(buf); return NULL; }
			buf = nb; cap *= 2;
		}
		n = recv(fd, buf + len, cap - len, 0);
		if (n > 0) { len += n; continue; }
		if (n == 0) break;
		if (errno == EINTR) continue;
		break;
	}
	buf[len] = '\0';
	*outlen = len;
	return buf;
}

static char *decode_chunked(const char *p, size_t avail, size_t *outlen)
{
	char *out = malloc(avail + 1);
	const char *end = p + avail;
	size_t olen = 0;
	if (!out) return NULL;
	while (p < end) {
		char *eol;
		unsigned long sz;
		char tmp[32];
		size_t n = 0;
		while (p + n < end && n < sizeof(tmp) - 1 && *p + n != '\r' && p[n] != '\n')
			n++;
		if (n == 0) break;
		memcpy(tmp, p, n); tmp[n] = '\0';
		sz = strtoul(tmp, NULL, 16);
		p += n;
		if (p + 1 < end && p[0] == '\r' && p[1] == '\n') p += 2;
		else if (p < end && *p == '\n') p++;
		if (sz == 0) break;
		if ((size_t)(end - p) < sz) sz = end - p;
		memcpy(out + olen, p, sz); olen += sz;
		p += sz;
		if (p + 1 < end && p[0] == '\r' && p[1] == '\n') p += 2;
		else if (p < end && *p == '\n') p++;
		if (eol) (void)eol;
	}
	out[olen] = '\0';
	*outlen = olen;
	return out;
}

static char *find_header_end(char *buf, size_t len)
{
	size_t i;
	for (i = 0; i + 3 < len; i++) {
		if (buf[i] == '\r' && buf[i + 1] == '\n' && buf[i + 2] == '\r' && buf[i + 3] == '\n')
			return buf + i;
	}
	for (i = 0; i + 1 < len; i++) {
		if (buf[i] == '\n' && buf[i + 1] == '\n')
			return buf + i;
	}
	return NULL;
}

static int parse_http_response(char *buf, size_t len, struct http_resp *resp)
{
	char *cur = buf;
	char *endbuf = buf + len;
	char *hend = NULL;
	int status = 0;
	int chunked = 0;
	long content_len = -1;
	char *body_start = NULL;

	memset(resp, 0, sizeof(*resp));
	for (;;) {
		char *eol, *hdr, *p;
		size_t hdrsize;
		hend = find_header_end(cur, (size_t)(endbuf - cur));
		if (!hend) return -1;
		if (sscanf(cur, "HTTP/%*s %d", &status) != 1) return -1;
		if (status >= 100 && status < 200) {
			/* skip interim response */
			if (hend[0] == '\r') cur = hend + 4;
			else cur = hend + 2;
			continue;
		}
		break;
	}
	/* skip status line */
	{
		char *nl = memchr(cur, '\n', (size_t)(hend - cur) + 2);
		if (!nl) return -1;
		cur = nl + 1;
	}
	/* parse headers without modifying response body */
	{
		char *line = cur;
		while (line < hend) {
			char *nl = memchr(line, '\n', (size_t)(hend - line));
			size_t llen = nl ? (size_t)(nl - line) : (size_t)(hend - line);
			char lbuf[1024];
			while (llen > 0 && (line[llen - 1] == '\r' || line[llen - 1] == '\n'))
				llen--;
			if (llen >= sizeof(lbuf)) llen = sizeof(lbuf) - 1;
			memcpy(lbuf, line, llen);
			lbuf[llen] = '\0';
			if (llen == 0) break;
			if (strncasecmp(lbuf, "Content-Length:", 15) == 0)
				content_len = strtol(lbuf + 15, NULL, 10);
			else if (strncasecmp(lbuf, "Transfer-Encoding:", 18) == 0) {
				if (strcasestr(lbuf + 18, "chunked")) chunked = 1;
			} else if (strncasecmp(lbuf, "Location:", 9) == 0) {
				free(resp->location);
				resp->location = strdup(trim_ws(lbuf + 9));
			} else if (strncasecmp(lbuf, "WWW-Authenticate:", 17) == 0) {
				free(resp->www_auth);
				resp->www_auth = strdup(trim_ws(lbuf + 17));
			} else if (strncasecmp(lbuf, "Set-Cookie:", 11) == 0) {
				char *v = trim_ws(lbuf + 11);
				char *semi = strchr(v, ';');
				if (semi) *semi = '\0';
				if (*v) {
					char *nc = NULL;
					if (http_cookie && *http_cookie)
						asprintf(&nc, "%s; %s", http_cookie, v);
					else
						nc = strdup(v);
					free(http_cookie);
					http_cookie = nc;
				}
			}
			if (!nl) break;
			line = nl + 1;
		}
	}
	if (hend[0] == '\r') body_start = hend + 4;
	else body_start = hend + 2;
	if (body_start > endbuf) body_start = endbuf;
	resp->status = status;
	if (chunked) {
		resp->body = decode_chunked(body_start, (size_t)(endbuf - body_start), &resp->body_len);
	} else {
		size_t avail = (size_t)(endbuf - body_start);
		size_t blen = avail;
		if (content_len >= 0 && (size_t)content_len < blen) blen = (size_t)content_len;
		resp->body = malloc(blen + 1);
		if (resp->body) {
			memcpy(resp->body, body_start, blen);
			resp->body[blen] = '\0';
			resp->body_len = blen;
		}
	}
	if (resp->body && resp->body_len == 0) {
		free(resp->body); resp->body = NULL;
	}
	return 0;
}

static int http_do_request(const char *url, const char *msg_out, const char *auth_header,
				struct http_resp *resp)
{
	char *host = NULL, *port = NULL, *path = NULL;
	char *hosthdr = NULL, *authline = NULL, *cookieline = NULL, *req = NULL;
	size_t body_len = msg_out ? strlen(msg_out) : 0;
	int fd = -1, ret = -1;
	size_t rawlen = 0;
	char *raw = NULL;

	memset(resp, 0, sizeof(*resp));
	if (parse_url(url, &host, &port, &path) != 0) {
		log_message(NAME, L_NOTICE, "invalid ACS URL: %s\n", url ? url : "(null)");
		return -1;
	}
	if (strcmp(port, "80") == 0)
		asprintf(&hosthdr, "%s", host);
	else
		asprintf(&hosthdr, "%s:%s", host, port);
	if (auth_header)
		asprintf(&authline, "Authorization: %s\r\n", auth_header);
	if (http_cookie && *http_cookie)
		asprintf(&cookieline, "Cookie: %s\r\n", http_cookie);

	if (asprintf(&req,
		"POST %s HTTP/1.1\r\n"
		"Host: %s\r\n"
		"User-Agent: easycwmp\r\n"
		"Accept: */*\r\n"
		"Content-Type: text/xml; charset=\"utf-8\"\r\n"
		"Content-Length: %zu\r\n"
		"Connection: close\r\n"
		"%s%s%s"
		"\r\n",
		path, hosthdr, body_len,
		authline ? authline : "",
		cookieline ? cookieline : "",
		msg_out ? "SOAPAction: \"\"\r\n" : "") < 0) {
		goto out;
	}

	fd = tcp_connect_timeout(host, port, 10);
	if (fd < 0) {
		log_message(NAME, L_NOTICE, "HTTP connect to %s:%s failed\n", host, port);
		goto out;
	}
	if (send_all(fd, req, strlen(req)) != 0) {
		log_message(NAME, L_NOTICE, "HTTP send request failed\n");
		goto out;
	}
	if (msg_out && body_len > 0 && send_all(fd, msg_out, body_len) != 0) {
		log_message(NAME, L_NOTICE, "HTTP send body failed\n");
		goto out;
	}
	raw = read_all(fd, &rawlen);
	if (!raw || rawlen == 0) {
		log_message(NAME, L_NOTICE, "HTTP empty response\n");
		goto out;
	}
	if (parse_http_response(raw, rawlen, resp) != 0) {
		log_message(NAME, L_NOTICE, "HTTP invalid response\n");
		goto out;
	}
	ret = 0;
out:
	if (fd >= 0) close(fd);
	free(raw); free(req); free(authline); free(cookieline); free(hosthdr);
	free(host); free(port); free(path);
	return ret;
}

static char *basic_auth_header(const char *user, const char *pass)
{
	char *raw = NULL, *b64 = NULL, *hdr = NULL;
	if (!user) user = "";
	if (!pass) pass = "";
	asprintf(&raw, "%s:%s", user, pass);
	if (!raw) return NULL;
	b64 = b64_encode((const unsigned char *)raw, strlen(raw));
	free(raw);
	if (!b64) return NULL;
	asprintf(&hdr, "Basic %s", b64);
	free(b64);
	return hdr;
}

struct digest_challenge {
	char realm[256];
	char nonce[256];
	char opaque[256];
	char qop[128];
	char algorithm[64];
};

static void parse_digest_challenge(const char *hdr, struct digest_challenge *dc)
{
	const char *p;
	memset(dc, 0, sizeof(*dc));
	if (!hdr) return;
	p = hdr;
	while (*p && !isspace((unsigned char)*p)) p++;
	while (*p) {
		const char *ks, *ke, *vs, *ve;
		char key[64], val[256];
		size_t kl, vl;
		while (*p && (isspace((unsigned char)*p) || *p == ',')) p++;
		if (!*p) break;
		ks = p;
		while (*p && *p != '=' && !isspace((unsigned char)*p) && *p != ',') p++;
		ke = p;
		while (*p && isspace((unsigned char)*p)) p++;
		if (*p != '=') { while (*p && *p != ',') p++; continue; }
		p++;
		while (*p && isspace((unsigned char)*p)) p++;
		if (*p == '"') {
			p++; vs = p;
			while (*p && *p != '"') p++;
			ve = p;
			if (*p == '"') p++;
		} else {
			vs = p;
			while (*p && *p != ',' && !isspace((unsigned char)*p)) p++;
			ve = p;
		}
		kl = ke - ks; if (kl >= sizeof(key)) kl = sizeof(key) - 1;
		memcpy(key, ks, kl); key[kl] = '\0';
		vl = ve - vs; if (vl >= sizeof(val)) vl = sizeof(val) - 1;
		memcpy(val, vs, vl); val[vl] = '\0';
		if (strcasecmp(key, "realm") == 0) snprintf(dc->realm, sizeof(dc->realm), "%s", val);
		else if (strcasecmp(key, "nonce") == 0) snprintf(dc->nonce, sizeof(dc->nonce), "%s", val);
		else if (strcasecmp(key, "opaque") == 0) snprintf(dc->opaque, sizeof(dc->opaque), "%s", val);
		else if (strcasecmp(key, "qop") == 0) snprintf(dc->qop, sizeof(dc->qop), "%s", val);
		else if (strcasecmp(key, "algorithm") == 0) snprintf(dc->algorithm, sizeof(dc->algorithm), "%s", val);
	}
}

static char *digest_auth_header(const char *challenge, const char *user, const char *pass,
				const char *method, const char *uri)
{
	struct digest_challenge dc;
	char *s = NULL, ha1[33], ha2[33], resp[33], cnonce[33], hdr[1024];
	char nc[16] = "00000001";
	int use_qop = 0;

	if (!user) user = "";
	if (!pass) pass = "";
	parse_digest_challenge(challenge, &dc);
	if (!dc.realm[0] || !dc.nonce[0]) return NULL;
	if (strstr(dc.qop, "auth"))
		use_qop = 1;
	asprintf(&s, "%s:%s:%s", user, dc.realm, pass);
	if (!s) return NULL;
	md5_hex_str(s, ha1);
	free(s);
	asprintf(&s, "%s:%s", method, uri);
	if (!s) return NULL;
	md5_hex_str(s, ha2);
	free(s);
	snprintf(cnonce, sizeof(cnonce), "%08lx%08x", (unsigned long)time(NULL), (unsigned)getpid());
	if (use_qop) {
		asprintf(&s, "%s:%s:%s:%s:auth:%s", ha1, dc.nonce, nc, cnonce, ha2);
	} else {
		asprintf(&s, "%s:%s:%s", ha1, dc.nonce, ha2);
	}
	if (!s) return NULL;
	md5_hex_str(s, resp);
	free(s);
	if (use_qop) {
		snprintf(hdr, sizeof(hdr),
			"Digest username=\"%s\", realm=\"%s\", nonce=\"%s\", uri=\"%s\", "
			"response=\"%s\", qop=auth, nc=%s, cnonce=\"%s\"%s%s%s",
			user, dc.realm, dc.nonce, uri, resp, nc, cnonce,
			dc.opaque[0] ? ", opaque=\"" : "", dc.opaque[0] ? dc.opaque : "",
			dc.opaque[0] ? "\"" : "");
	} else {
		snprintf(hdr, sizeof(hdr),
			"Digest username=\"%s\", realm=\"%s\", nonce=\"%s\", uri=\"%s\", "
			"response=\"%s\"%s%s%s",
			user, dc.realm, dc.nonce, uri, resp,
			dc.opaque[0] ? ", opaque=\"" : "", dc.opaque[0] ? dc.opaque : "",
			dc.opaque[0] ? "\"" : "");
	}
	return strdup(hdr);
}

int
http_client_init(void)
{
	const char *u;
	if (http_redirect_url)
		u = http_redirect_url;
	else if (config && config->acs && config->acs->url)
		u = config->acs->url;
	else
		return -1;
	free(http_c.url);
	http_c.url = strdup(u);
	if (!http_c.url)
		return -1;
	log_message(NAME, L_DEBUG, "+++ HTTP CLIENT CONFIGURATION +++\n");
	log_message(NAME, L_DEBUG, "url: %s\n", http_c.url);
	log_message(NAME, L_DEBUG, "--- HTTP CLIENT CONFIGURATION ---\n");
	if (strncasecmp(http_c.url, "http://", 7) != 0) {
		log_message(NAME, L_NOTICE, "unsupported ACS URL scheme (only http:// is supported on this build)\n");
		return -1;
	}
	log_message(NAME, L_NOTICE, "configured acs url %s\n", http_c.url);
	return 0;
}

void
http_client_exit(void)
{
	free(http_c.url);
	http_c.url = NULL;
	free(http_cookie);
	http_cookie = NULL;
}

int8_t
http_send_message(char *msg_out, char **msg_in)
{
	char *current = NULL;
	char *auth = NULL;
	int redirects = 0;
	int8_t ret = -1;
	const char *user = (config && config->acs && config->acs->username) ? config->acs->username : "";
	const char *pass = (config && config->acs && config->acs->password) ? config->acs->password : "";

	if (msg_in) *msg_in = NULL;
	if (!http_c.url)
		return -1;
	current = strdup(http_c.url);
	if (!current)
		return -1;

	while (redirects++ < 5) {
		struct http_resp resp;
		char *host = NULL, *port = NULL, *path = NULL;
		int rc;

		memset(&resp, 0, sizeof(resp));
		if (msg_out) {
			log_message(NAME, L_DEBUG, "+++ SEND HTTP REQUEST +++\n%s\n", msg_out);
			log_message(NAME, L_DEBUG, "--- SEND HTTP REQUEST ---\n");
		} else {
			log_message(NAME, L_DEBUG, "+++ SEND EMPTY HTTP REQUEST +++\n");
		}
		auth = NULL;
		if (user && user[0])
			auth = basic_auth_header(user, pass);
		rc = http_do_request(current, msg_out, auth, &resp);
		free(auth); auth = NULL;
		if (rc != 0) {
			log_message(NAME, L_NOTICE, "sending http message failed\n");
			http_resp_free(&resp);
			break;
		}
		if (resp.status == 401 && resp.www_auth) {
			if (strncasecmp(resp.www_auth, "Digest", 6) == 0 && user && user[0]) {
				if (parse_url(current, &host, &port, &path) == 0) {
					auth = digest_auth_header(resp.www_auth, user, pass, "POST", path);
					free(host); free(port); free(path);
				}
				http_resp_free(&resp);
				memset(&resp, 0, sizeof(resp));
				if (auth) {
					rc = http_do_request(current, msg_out, auth, &resp);
					free(auth); auth = NULL;
				} else {
					rc = -1;
				}
				if (rc != 0) {
					log_message(NAME, L_NOTICE, "HTTP digest auth retry failed\n");
					http_resp_free(&resp);
					break;
				}
			} else if (strncasecmp(resp.www_auth, "Basic", 5) == 0) {
				log_message(NAME, L_NOTICE, "HTTP Basic authentication failed\n");
				http_resp_free(&resp);
				break;
			}
		}
		if (resp.status == 302 || resp.status == 307) {
			char *next = resp.location ? resolve_redirect(current, resp.location) : NULL;
			if (next) {
				free(http_redirect_url);
				http_redirect_url = strdup(next);
				free(http_c.url);
				http_c.url = strdup(next);
				free(current);
				current = next;
				http_resp_free(&resp);
				continue;
			}
			log_message(NAME, L_NOTICE, "HTTP redirect without valid Location\n");
			http_resp_free(&resp);
			break;
		}
		if (resp.status == 200 || resp.status == 204) {
			if (resp.body && resp.body_len > 0 && msg_in) {
				log_message(NAME, L_DEBUG, "+++ RECEIVED HTTP RESPONSE +++\n%s\n", resp.body);
				log_message(NAME, L_DEBUG, "--- RECEIVED HTTP RESPONSE ---\n");
				*msg_in = resp.body;
				resp.body = NULL;
			} else {
				log_message(NAME, L_DEBUG, "+++ RECEIVED EMPTY HTTP RESPONSE +++\n");
				if (msg_in) *msg_in = NULL;
			}
			ret = 0;
			http_resp_free(&resp);
			break;
		}
		log_message(NAME, L_NOTICE, "HTTP request failed with status %d\n", resp.status);
		http_resp_free(&resp);
		break;
	}
	free(current);
	return ret;
}


void
http_server_init(void)
{
	http_digest_init_nonce_priv_key();

	http_s.http_event.cb = http_new_client;

	http_s.http_event.fd = usock(USOCK_TCP | USOCK_SERVER | USOCK_NOCLOEXEC | USOCK_NONBLOCK, "0.0.0.0", config->local->port);
	uloop_fd_add(&http_s.http_event, ULOOP_READ | ULOOP_EDGE_TRIGGER);

	log_message(NAME, L_DEBUG, "+++ HTTP SERVER CONFIGURATION +++\n");
	if (config->local->ip)
		log_message(NAME, L_DEBUG, "ip: '%s'\n", config->local->ip);
	else
		log_message(NAME, L_DEBUG, "NOT BOUND TO IP\n");
	log_message(NAME, L_DEBUG, "port: '%s'\n", config->local->port);
	log_message(NAME, L_DEBUG, "--- HTTP SERVER CONFIGURATION ---\n");

	log_message(NAME, L_NOTICE, "http server initialized\n");
}

static void
http_new_client(struct uloop_fd *ufd, unsigned events)
{
	struct timeval t;
	int cr_auth_type = config->local->cr_auth_type;
	char buffer[BUFSIZ];
	char *auth_digest, *auth_basic;
	int8_t auth_status = 0;
	FILE *fp;
	int cnt = 0;

	t.tv_sec = 60;
	t.tv_usec = 0;

	for (;;) {
		int  client = -1, last_client = -1;
		while ((last_client = accept(ufd->fd, NULL, NULL)) >= 0) {
			if (client >= 0)
				close(client);
			client = last_client;
		}
		/* set one minute timeout */
		if (setsockopt(ufd->fd, SOL_SOCKET, SO_RCVTIMEO, (char *)&t, sizeof t)) {
			log_message(NAME, L_DEBUG, "setsockopt() failed\n");
		}
		if (client < 0) {
			break;
		}
		fp = fdopen(client, "r+");
		if (fp == NULL) {
			close(client);
			continue;
		}

		log_message(NAME, L_DEBUG, "+++ RECEIVED HTTP REQUEST +++\n");
		*buffer = '\0';
		while (fgets(buffer, sizeof(buffer), fp)) {
			char *username = config->local->username;
			char *password = config->local->password;
			if (!username || !password) {
				// if we dont have username or password configured proceed with connecting to ACS
				auth_status = 1;
			}
			else if ((cr_auth_type == AUTH_DIGEST) && (auth_digest = strstr(buffer, "Authorization: Digest "))) {
				if (http_digest_auth_check("GET", "/", auth_digest + strlen("Authorization: Digest "), REALM, username, password, 300) == MHD_YES)
					auth_status = 1;
				else {
					auth_status = 0;
					log_message(NAME, L_NOTICE, "Connection Request authorization failed\n");
				}
			}
			else if ((cr_auth_type == AUTH_BASIC) && (auth_basic = strstr(buffer, "Authorization: Basic "))) {
				if (http_basic_auth_check(buffer ,username, password) == MHD_YES)
					auth_status = 1;
				else {
					auth_status = 0;
					log_message(NAME, L_NOTICE, "Connection Request authorization failed\n");
				}
			}
			if (buffer[0] == '\r' || buffer[0] == '\n') {
				/* end of http request (empty line) */
				goto http_end;
			}
		}

http_end:
		if (*buffer) {
			fflush(fp);
			if (auth_status) {
				fputs("HTTP/1.1 200 OK\r\n", fp);
				fputs("Content-Length: 0\r\n", fp);
				fputs("Connection: close\r\n", fp);
				log_message(NAME, L_DEBUG, "+++ HTTP SERVER CONNECTION SUCCESS +++\n");
				log_message(NAME, L_NOTICE, "ACS initiated connection\n");
				cwmp_connection_request(EVENT_CONNECTION_REQUEST);
			}
			else {
				fputs("HTTP/1.1 401 Unauthorized\r\n", fp);
				fputs("Content-Length: 0\r\n", fp);
				fputs("Connection: close\r\n", fp);
				if (cr_auth_type == AUTH_BASIC) {
					http_basic_auth_fail_response(fp, REALM);
				}
				else {
					http_digest_auth_fail_response(fp, "GET", "/", REALM, OPAQUE);
				}
				fputs("\r\n", fp);
			}
			fputs("\r\n", fp);
		}
		else {
			fputs("HTTP/1.1 409 Conflict\r\nConnection: close\r\n\r\n", fp);
		}
		fflush(fp);
		fclose(fp);
		close(client);
		log_message(NAME, L_DEBUG, "--- RECEIVED HTTP REQUEST ---\n");
		break;
	}
}
