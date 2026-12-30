/*
 * Minimal HTTP client replacements for easycwmp (raw sockets, HTTP-only).
 * Original EasyCwmp code Copyright (C) 2012-2015 PIVA SOFTWARE.
 */

#ifndef _EASYCWMP_HTTP_H__
#define _EASYCWMP_HTTP_H__

#include <stdint.h>

#include <libubox/uloop.h>

static char *fc_cookies = "/tmp/easycwmp_cookies";
struct http_client
{
	char *url;
};

struct http_server
{
	struct uloop_fd http_event;
};

int http_client_init(void);
void http_client_exit(void);
int8_t http_send_message(char *msg_out, char **msg_in);

void http_server_init(void);
static void http_new_client(struct uloop_fd *ufd, unsigned events);
static void http_del_client(struct uloop_process *uproc, int ret);

#endif
