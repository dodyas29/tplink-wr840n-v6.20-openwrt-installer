/* Minimal config.h for building microxml against musl/OpenWrt. */
#ifndef _MICROXML_CONFIG_H_
#define _MICROXML_CONFIG_H_
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <ctype.h>
#define MXML_VERSION "microxml-1.0"
#define HAVE_LONG_LONG 1
#define HAVE_SNPRINTF 1
#define HAVE_VSNPRINTF 1
#define HAVE_STRDUP 1
extern char *_mxml_strdupf(const char *, ...);
extern char *_mxml_vstrdupf(const char *, va_list);
#endif
