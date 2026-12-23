// Blocking OS sockets behind the TcpStream host FFI example.
//
// MoonBit's own socket support is asynchronous and the Frost host FFI is
// synchronous, so the example talks to the operating system's blocking socket
// API directly through a native stub. The echo server runs in a plain OS
// thread that never touches MoonBit values.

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
typedef SOCKET frost_socket_t;
#define FROST_INVALID_SOCKET INVALID_SOCKET
static int frost_sock_close(frost_socket_t sock) { return closesocket(sock); }
static int frost_sock_error_code(void) { return WSAGetLastError(); }
static int frost_ensure_sockets(void) {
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
static void frost_format_error(const char *what, int code, char *out, size_t out_len) {
  snprintf(out, out_len, "%s: winsock error %d", what, code);
}
#else
#include <arpa/inet.h>
#include <errno.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>
typedef int frost_socket_t;
#define FROST_INVALID_SOCKET (-1)
static int frost_sock_close(frost_socket_t sock) { return close(sock); }
static int frost_sock_error_code(void) { return errno; }
static int frost_ensure_sockets(void) { return 0; }
static void frost_format_error(const char *what, int code, char *out, size_t out_len) {
  snprintf(out, out_len, "%s: %s", what, strerror(code));
}
#endif

static char frost_last_error[256];

static void frost_clear_error(void) {
  frost_last_error[0] = '\0';
}

static void frost_set_error_text(const char *what, int code) {
  frost_format_error(what, code, frost_last_error, sizeof(frost_last_error));
}

static int frost_send_all(frost_socket_t sock, const uint8_t *data, int32_t len) {
  int32_t sent = 0;
  while (sent < len) {
    int flags = 0;
#ifdef MSG_NOSIGNAL
    flags = MSG_NOSIGNAL;
#endif
    int written = (int)send(sock, (const char *)(data + sent), len - sent, flags);
    if (written <= 0) {
      int code = frost_sock_error_code();
#ifndef _WIN32
      if (code == EINTR) {
        continue;
      }
#endif
      frost_set_error_text("send", code);
      return -1;
    }
    sent += written;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int64_t frost_tcp_connect(moonbit_bytes_t host, int32_t port) {
  frost_clear_error();
  if (frost_ensure_sockets() < 0) {
    frost_set_error_text("winsock startup", frost_sock_error_code());
    return -1;
  }
  int32_t host_len = Moonbit_array_length(host);
  if (host_len <= 0 || host_len >= 256) {
    frost_set_error_text("invalid host name", 0);
    return -1;
  }
  if (port <= 0 || port > 65535) {
    frost_set_error_text("invalid port", 0);
    return -1;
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
  struct addrinfo *results = NULL;
  int resolved = getaddrinfo(host_text, port_text, &hints, &results);
  if (resolved != 0) {
    frost_set_error_text("resolve", resolved);
    return -1;
  }

  frost_socket_t connected = FROST_INVALID_SOCKET;
  for (struct addrinfo *entry = results; entry != NULL; entry = entry->ai_next) {
    frost_socket_t sock = socket(entry->ai_family, entry->ai_socktype, entry->ai_protocol);
    if (sock == FROST_INVALID_SOCKET) {
      continue;
    }
    if (connect(sock, entry->ai_addr, (int)entry->ai_addrlen) == 0) {
      int one = 1;
      setsockopt(sock, IPPROTO_TCP, TCP_NODELAY, (const char *)&one, sizeof(one));
      connected = sock;
      break;
    }
    frost_sock_close(sock);
  }
  freeaddrinfo(results);
  if (connected == FROST_INVALID_SOCKET) {
    frost_set_error_text("connect", frost_sock_error_code());
    return -1;
  }
  return (int64_t)(intptr_t)connected;
}

MOONBIT_FFI_EXPORT
int32_t frost_tcp_send(int64_t handle, moonbit_bytes_t data) {
  frost_clear_error();
  frost_socket_t sock = (frost_socket_t)(intptr_t)handle;
  int32_t len = Moonbit_array_length(data);
  return frost_send_all(sock, data, len);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t frost_tcp_recv(int64_t handle, int32_t max_len) {
  frost_clear_error();
  frost_socket_t sock = (frost_socket_t)(intptr_t)handle;
  if (max_len <= 0) {
    return moonbit_make_bytes_raw(0);
  }
  if (max_len > 4096) {
    max_len = 4096;
  }
  uint8_t buffer[4096];
  int received = 0;
  for (;;) {
    received = (int)recv(sock, (char *)buffer, max_len, 0);
    if (received >= 0) {
      break;
    }
    int code = frost_sock_error_code();
#ifndef _WIN32
    if (code == EINTR) {
      continue;
    }
#endif
    frost_set_error_text("recv", code);
    return moonbit_make_bytes_raw(0);
  }
  moonbit_bytes_t result = moonbit_make_bytes_raw(received);
  if (received > 0) {
    memcpy(result, buffer, received);
  }
  return result;
}

MOONBIT_FFI_EXPORT
void frost_tcp_close(int64_t handle) {
  frost_socket_t sock = (frost_socket_t)(intptr_t)handle;
  frost_sock_close(sock);
}

MOONBIT_FFI_EXPORT
int32_t frost_tcp_has_error(void) {
  return frost_last_error[0] != '\0';
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t frost_tcp_last_error(void) {
  int32_t len = (int32_t)strlen(frost_last_error);
  moonbit_bytes_t result = moonbit_make_bytes_raw(len);
  memcpy(result, frost_last_error, len);
  return result;
}

// --- Echo server used by the example -------------------------------------

static frost_socket_t echo_accept_loop(frost_socket_t server) {
  for (;;) {
    frost_socket_t conn = accept(server, NULL, NULL);
    if (conn == FROST_INVALID_SOCKET) {
      break;
    }
    uint8_t buffer[4096];
    for (;;) {
      int got = (int)recv(conn, (char *)buffer, sizeof(buffer), 0);
      if (got <= 0) {
        break;
      }
      if (frost_send_all(conn, buffer, got) < 0) {
        break;
      }
    }
    frost_sock_close(conn);
  }
  frost_sock_close(server);
  return 0;
}

#ifdef _WIN32
static DWORD WINAPI echo_thread_entry(LPVOID arg) {
  echo_accept_loop((frost_socket_t)(intptr_t)arg);
  return 0;
}
#else
static void *echo_thread_entry(void *arg) {
  echo_accept_loop((frost_socket_t)(intptr_t)arg);
  return NULL;
}
#endif

/// Start a loopback TCP echo server on a random port and return the port, or
/// -1 on failure.
MOONBIT_FFI_EXPORT
int32_t frost_tcp_start_echo_server(void) {
  frost_clear_error();
  if (frost_ensure_sockets() < 0) {
    frost_set_error_text("winsock startup", frost_sock_error_code());
    return -1;
  }
  frost_socket_t server = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (server == FROST_INVALID_SOCKET) {
    frost_set_error_text("socket", frost_sock_error_code());
    return -1;
  }
  int one = 1;
  setsockopt(server, SOL_SOCKET, SO_REUSEADDR, (const char *)&one, sizeof(one));
  struct sockaddr_in addr;
  memset(&addr, 0, sizeof(addr));
  addr.sin_family = AF_INET;
  addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  addr.sin_port = htons(0);
  if (bind(server, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
    frost_set_error_text("bind", frost_sock_error_code());
    frost_sock_close(server);
    return -1;
  }
  if (listen(server, 16) != 0) {
    frost_set_error_text("listen", frost_sock_error_code());
    frost_sock_close(server);
    return -1;
  }
  socklen_t addr_len = sizeof(addr);
  if (getsockname(server, (struct sockaddr *)&addr, &addr_len) != 0) {
    frost_set_error_text("getsockname", frost_sock_error_code());
    frost_sock_close(server);
    return -1;
  }
#ifdef _WIN32
  HANDLE thread = CreateThread(NULL, 0, echo_thread_entry, (LPVOID)(intptr_t)server, 0, NULL);
  if (thread == NULL) {
    frost_set_error_text("CreateThread", frost_sock_error_code());
    frost_sock_close(server);
    return -1;
  }
  CloseHandle(thread);
#else
  pthread_t thread;
  if (pthread_create(&thread, NULL, echo_thread_entry, (void *)(intptr_t)server) != 0) {
    frost_set_error_text("pthread_create", errno);
    frost_sock_close(server);
    return -1;
  }
  pthread_detach(thread);
#endif
  return (int32_t)ntohs(addr.sin_port);
}
