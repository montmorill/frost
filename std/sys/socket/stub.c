// A thin, faithful translation of <sys/socket.h> (and the few address helpers
// from <netdb.h> / <sys/un.h>-style APIs) over POSIX sockets and Winsock.
//
// The functions mirror the POSIX result conventions: operations answer 0 or a
// non-negative count on success and -1 on failure, with the operating system
// error code saved for `frost_sys_last_error` and a readable message for
// `frost_sys_error_message`. Socket addresses travel as raw `sockaddr` bytes;
// the helpers at the bottom only read and format them.

#include <moonbit.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#if defined(_MSC_VER)
#pragma comment(lib, "ws2_32.lib")
#endif
typedef SOCKET sys_socket_t;
#define SYS_INVALID_SOCKET INVALID_SOCKET
static int sys_sock_close(sys_socket_t sock) { return closesocket(sock); }
static int sys_sock_error_code(void) { return WSAGetLastError(); }
static int sys_ensure_sockets(void) {
  static int started = 0;
  if (!started) {
    WSADATA data;
    if (WSAStartup(MAKEWORD(2, 2), &data) != 0) {
      return -1;
    }
    started = 1;
  }
  return 0;
}
#ifndef SHUT_RD
#define SHUT_RD SD_RECEIVE
#endif
#ifndef SHUT_WR
#define SHUT_WR SD_SEND
#endif
#ifndef SHUT_RDWR
#define SHUT_RDWR SD_BOTH
#endif
#else
#include <arpa/inet.h>
#include <errno.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>
typedef int sys_socket_t;
#define SYS_INVALID_SOCKET (-1)
static int sys_sock_close(sys_socket_t sock) { return close(sock); }
static int sys_sock_error_code(void) { return errno; }
static int sys_ensure_sockets(void) { return 0; }
#endif

static int32_t sys_last_error_code = 0;
static char sys_last_error_message[256];

static void sys_clear_error(void) {
  sys_last_error_code = 0;
  sys_last_error_message[0] = '\0';
}

static void sys_set_error_text(int32_t code, const char *text) {
  sys_last_error_code = code;
  snprintf(sys_last_error_message, sizeof(sys_last_error_message), "%s", text);
}

static void sys_set_os_error(void) {
  int code = sys_sock_error_code();
  sys_last_error_code = code;
#ifdef _WIN32
  char *message = NULL;
  DWORD written = FormatMessageA(
      FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
      NULL, (DWORD)code, 0, (LPSTR)&message, 0, NULL);
  if (written > 0 && message != NULL) {
    while (written > 0 && (message[written - 1] == '\n' || message[written - 1] == '\r')) {
      message[--written] = '\0';
    }
    snprintf(sys_last_error_message, sizeof(sys_last_error_message), "%s", message);
  } else {
    snprintf(sys_last_error_message, sizeof(sys_last_error_message), "winsock error %d", code);
  }
  if (message != NULL) {
    LocalFree(message);
  }
#else
  snprintf(sys_last_error_message, sizeof(sys_last_error_message), "%s", strerror(code));
#endif
}

static void sys_set_resolve_error(int code) {
  sys_last_error_code = code;
#ifdef _WIN32
  snprintf(sys_last_error_message, sizeof(sys_last_error_message), "%s", gai_strerrorA(code));
#else
  snprintf(sys_last_error_message, sizeof(sys_last_error_message), "%s", gai_strerror(code));
#endif
}

static int sys_retry_syscall_enabled(void) {
  return 1;
}

// --- Constants --------------------------------------------------------------

#ifdef AF_UNSPEC
MOONBIT_FFI_EXPORT int32_t frost_sys_af_unspec(void) { return AF_UNSPEC; }
#endif
MOONBIT_FFI_EXPORT int32_t frost_sys_af_inet(void) { return AF_INET; }
#ifdef AF_INET6
MOONBIT_FFI_EXPORT int32_t frost_sys_af_inet6(void) { return AF_INET6; }
#endif
MOONBIT_FFI_EXPORT int32_t frost_sys_sock_stream(void) { return SOCK_STREAM; }
MOONBIT_FFI_EXPORT int32_t frost_sys_sock_dgram(void) { return SOCK_DGRAM; }
MOONBIT_FFI_EXPORT int32_t frost_sys_ipproto_tcp(void) { return IPPROTO_TCP; }
MOONBIT_FFI_EXPORT int32_t frost_sys_ipproto_udp(void) { return IPPROTO_UDP; }
MOONBIT_FFI_EXPORT int32_t frost_sys_sol_socket(void) { return SOL_SOCKET; }
MOONBIT_FFI_EXPORT int32_t frost_sys_so_reuseaddr(void) { return SO_REUSEADDR; }
MOONBIT_FFI_EXPORT int32_t frost_sys_so_keepalive(void) { return SO_KEEPALIVE; }
MOONBIT_FFI_EXPORT int32_t frost_sys_so_rcvbuf(void) { return SO_RCVBUF; }
MOONBIT_FFI_EXPORT int32_t frost_sys_so_sndbuf(void) { return SO_SNDBUF; }
#ifdef TCP_NODELAY
MOONBIT_FFI_EXPORT int32_t frost_sys_tcp_nodelay(void) { return TCP_NODELAY; }
#else
MOONBIT_FFI_EXPORT int32_t frost_sys_tcp_nodelay(void) { return -1; }
#endif
MOONBIT_FFI_EXPORT int32_t frost_sys_shut_rd(void) { return SHUT_RD; }
MOONBIT_FFI_EXPORT int32_t frost_sys_shut_wr(void) { return SHUT_WR; }
MOONBIT_FFI_EXPORT int32_t frost_sys_shut_rdwr(void) { return SHUT_RDWR; }
#ifdef MSG_PEEK
MOONBIT_FFI_EXPORT int32_t frost_sys_msg_peek(void) { return MSG_PEEK; }
#else
MOONBIT_FFI_EXPORT int32_t frost_sys_msg_peek(void) { return 0; }
#endif
#ifdef MSG_NOSIGNAL
MOONBIT_FFI_EXPORT int32_t frost_sys_msg_nosignal(void) { return MSG_NOSIGNAL; }
#else
MOONBIT_FFI_EXPORT int32_t frost_sys_msg_nosignal(void) { return 0; }
#endif

// --- sys/socket.h calls -----------------------------------------------------

MOONBIT_FFI_EXPORT
int64_t frost_sys_socket(int32_t domain, int32_t kind, int32_t protocol) {
  sys_clear_error();
  if (sys_ensure_sockets() < 0) {
    sys_set_os_error();
    return -1;
  }
  sys_socket_t sock = socket(domain, kind, protocol);
  if (sock == SYS_INVALID_SOCKET) {
    sys_set_os_error();
    return -1;
  }
  return (int64_t)(intptr_t)sock;
}

MOONBIT_FFI_EXPORT
int32_t frost_sys_connect(int64_t handle, moonbit_bytes_t addr) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  int32_t len = Moonbit_array_length(addr);
  for (;;) {
    if (connect(sock, (const struct sockaddr *)addr, (int)len) == 0) {
      return 0;
    }
    int code = sys_sock_error_code();
#ifndef _WIN32
    if (sys_retry_syscall_enabled() && code == EINTR) {
      continue;
    }
#endif
    sys_set_os_error();
    return -1;
  }
}

MOONBIT_FFI_EXPORT
int32_t frost_sys_bind(int64_t handle, moonbit_bytes_t addr) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  int32_t len = Moonbit_array_length(addr);
  if (bind(sock, (const struct sockaddr *)addr, (int)len) != 0) {
    sys_set_os_error();
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t frost_sys_listen(int64_t handle, int32_t backlog) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  if (listen(sock, backlog) != 0) {
    sys_set_os_error();
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int64_t frost_sys_accept(int64_t handle) {
  sys_clear_error();
  sys_socket_t listener = (sys_socket_t)(intptr_t)handle;
  for (;;) {
    sys_socket_t conn = accept(listener, NULL, NULL);
    if (conn == SYS_INVALID_SOCKET) {
      int code = sys_sock_error_code();
#ifndef _WIN32
      if (code == EINTR) {
        continue;
      }
#endif
      sys_set_os_error();
      return -1;
    }
    return (int64_t)(intptr_t)conn;
  }
}

MOONBIT_FFI_EXPORT
int32_t frost_sys_send(int64_t handle, moonbit_bytes_t data, int32_t flags) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  int32_t len = Moonbit_array_length(data);
  int written = (int)send(sock, (const char *)data, len, flags);
  if (written < 0) {
    sys_set_os_error();
    return -1;
  }
  return (int32_t)written;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t frost_sys_recv(int64_t handle, int32_t max_len, int32_t flags) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  if (max_len <= 0) {
    return moonbit_make_bytes_raw(0);
  }
  if (max_len > 65536) {
    max_len = 65536;
  }
  uint8_t *buffer = (uint8_t *)malloc((size_t)max_len);
  if (buffer == NULL) {
    sys_set_error_text(-1, "out of memory");
    return moonbit_make_bytes_raw(0);
  }
  int received = 0;
  for (;;) {
    received = (int)recv(sock, (char *)buffer, max_len, flags);
    if (received >= 0) {
      break;
    }
    int code = sys_sock_error_code();
#ifndef _WIN32
    if (code == EINTR) {
      continue;
    }
#endif
    free(buffer);
    sys_set_os_error();
    return moonbit_make_bytes_raw(0);
  }
  moonbit_bytes_t result = moonbit_make_bytes_raw(received);
  if (received > 0) {
    memcpy(result, buffer, received);
  }
  free(buffer);
  return result;
}

MOONBIT_FFI_EXPORT
int32_t frost_sys_shutdown(int64_t handle, int32_t how) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  if (shutdown(sock, how) != 0) {
    sys_set_os_error();
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t frost_sys_close(int64_t handle) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  if (sys_sock_close(sock) != 0) {
    sys_set_os_error();
    return -1;
  }
  return 0;
}

// --- setsockopt / getsockopt ------------------------------------------------

MOONBIT_FFI_EXPORT
int32_t frost_sys_setsockopt(
  int64_t handle,
  int32_t level,
  int32_t optname,
  moonbit_bytes_t value
) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  int32_t len = Moonbit_array_length(value);
  if (setsockopt(sock, level, optname, (const char *)value, len) != 0) {
    sys_set_os_error();
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t frost_sys_setsockopt_int(
  int64_t handle,
  int32_t level,
  int32_t optname,
  int32_t value
) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  if (setsockopt(sock, level, optname, (const char *)&value, sizeof(value)) != 0) {
    sys_set_os_error();
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t frost_sys_getsockopt(
  int64_t handle,
  int32_t level,
  int32_t optname,
  int32_t max_len
) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  if (max_len <= 0 || max_len > 4096) {
    max_len = 4096;
  }
  uint8_t *buffer = (uint8_t *)malloc((size_t)max_len);
  if (buffer == NULL) {
    sys_set_error_text(-1, "out of memory");
    return moonbit_make_bytes_raw(0);
  }
  socklen_t len = max_len;
  if (getsockopt(sock, level, optname, (char *)buffer, &len) != 0) {
    free(buffer);
    sys_set_os_error();
    return moonbit_make_bytes_raw(0);
  }
  if ((int32_t)len > max_len) {
    len = max_len;
  }
  moonbit_bytes_t result = moonbit_make_bytes_raw((int32_t)len);
  memcpy(result, buffer, (size_t)len);
  free(buffer);
  return result;
}

MOONBIT_FFI_EXPORT
int32_t frost_sys_getsockopt_int(int64_t handle, int32_t level, int32_t optname) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  int32_t value = 0;
  socklen_t len = sizeof(value);
  if (getsockopt(sock, level, optname, (char *)&value, &len) != 0) {
    sys_set_os_error();
    return -1;
  }
  return value;
}

// --- getaddrinfo / getsockname / getpeername helpers ------------------------

MOONBIT_FFI_EXPORT
moonbit_bytes_t frost_sys_resolve(moonbit_bytes_t host, int32_t port, int32_t passive) {
  sys_clear_error();
  if (sys_ensure_sockets() < 0) {
    sys_set_os_error();
    return moonbit_make_bytes_raw(0);
  }
  int32_t host_len = Moonbit_array_length(host);
  if (host_len <= 0 || host_len >= 256) {
    sys_set_error_text(-1, "invalid host name");
    return moonbit_make_bytes_raw(0);
  }
  if (port < 0 || port > 65535) {
    sys_set_error_text(-1, "invalid port");
    return moonbit_make_bytes_raw(0);
  }
  char host_text[256];
  memcpy(host_text, host, host_len);
  host_text[host_len] = '\0';
  char port_text[16];
  snprintf(port_text, sizeof(port_text), "%d", port);

  struct addrinfo hints;
  memset(&hints, 0, sizeof(hints));
  hints.ai_family = AF_UNSPEC;
  hints.ai_socktype = SOCK_STREAM;
  hints.ai_protocol = IPPROTO_TCP;
  hints.ai_flags = passive ? AI_PASSIVE : 0;
  struct addrinfo *results = NULL;
  int resolved = getaddrinfo(host_text, port_text, &hints, &results);
  if (resolved != 0) {
    sys_set_resolve_error(resolved);
    return moonbit_make_bytes_raw(0);
  }
  struct addrinfo *entry = results;
  moonbit_bytes_t result = moonbit_make_bytes_raw((int32_t)entry->ai_addrlen);
  memcpy(result, entry->ai_addr, (size_t)entry->ai_addrlen);
  freeaddrinfo(results);
  return result;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t frost_sys_getsockname(int64_t handle) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  struct sockaddr_storage addr;
  socklen_t len = sizeof(addr);
  if (getsockname(sock, (struct sockaddr *)&addr, &len) != 0) {
    sys_set_os_error();
    return moonbit_make_bytes_raw(0);
  }
  moonbit_bytes_t result = moonbit_make_bytes_raw((int32_t)len);
  memcpy(result, &addr, (size_t)len);
  return result;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t frost_sys_getpeername(int64_t handle) {
  sys_clear_error();
  sys_socket_t sock = (sys_socket_t)(intptr_t)handle;
  struct sockaddr_storage addr;
  socklen_t len = sizeof(addr);
  if (getpeername(sock, (struct sockaddr *)&addr, &len) != 0) {
    sys_set_os_error();
    return moonbit_make_bytes_raw(0);
  }
  moonbit_bytes_t result = moonbit_make_bytes_raw((int32_t)len);
  memcpy(result, &addr, (size_t)len);
  return result;
}

MOONBIT_FFI_EXPORT
int32_t frost_sys_addr_family(moonbit_bytes_t addr) {
  if (Moonbit_array_length(addr) < (int32_t)sizeof(uint16_t)) {
    return -1;
  }
  uint16_t family;
  memcpy(&family, addr, sizeof(family));
  return (int32_t)family;
}

MOONBIT_FFI_EXPORT
int32_t frost_sys_addr_port(moonbit_bytes_t addr) {
  int32_t len = Moonbit_array_length(addr);
  if (len < (int32_t)sizeof(struct sockaddr_in)) {
    return -1;
  }
  const struct sockaddr *sa = (const struct sockaddr *)addr;
  if (sa->sa_family == AF_INET) {
    const struct sockaddr_in *in = (const struct sockaddr_in *)addr;
    return (int32_t)ntohs(in->sin_port);
  }
#ifdef AF_INET6
  if (sa->sa_family == AF_INET6 && len >= (int32_t)sizeof(struct sockaddr_in6)) {
    const struct sockaddr_in6 *in6 = (const struct sockaddr_in6 *)addr;
    return (int32_t)ntohs(in6->sin6_port);
  }
#endif
  return -1;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t frost_sys_addr_text(moonbit_bytes_t addr) {
  sys_clear_error();
  int32_t len = Moonbit_array_length(addr);
  char host[128];
  char service[32];
  if (getnameinfo(
        (const struct sockaddr *)addr,
        (socklen_t)len,
        host,
        sizeof(host),
        service,
        sizeof(service),
        NI_NUMERICHOST | NI_NUMERICSERV
      ) != 0) {
    sys_set_os_error();
    return moonbit_make_bytes_raw(0);
  }
  char combined[192];
  int written;
  if (frost_sys_addr_family(addr) == AF_INET6) {
    written = snprintf(combined, sizeof(combined), "[%s]:%s", host, service);
  } else {
    written = snprintf(combined, sizeof(combined), "%s:%s", host, service);
  }
  if (written < 0) {
    sys_set_error_text(-1, "cannot format address");
    return moonbit_make_bytes_raw(0);
  }
  if (written > (int)sizeof(combined)) {
    written = (int)sizeof(combined);
  }
  moonbit_bytes_t result = moonbit_make_bytes_raw(written);
  memcpy(result, combined, (size_t)written);
  return result;
}

// --- Errors -----------------------------------------------------------------

MOONBIT_FFI_EXPORT
int32_t frost_sys_last_error(void) {
  return sys_last_error_code;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t frost_sys_error_message(void) {
  int32_t len = (int32_t)strlen(sys_last_error_message);
  moonbit_bytes_t result = moonbit_make_bytes_raw(len);
  memcpy(result, sys_last_error_message, (size_t)len);
  return result;
}
