// Loopback TCP echo server used by the TcpStream host FFI example.
//
// The server runs in a plain OS thread and never touches MoonBit values.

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
typedef SOCKET echo_socket_t;
#define ECHO_INVALID_SOCKET INVALID_SOCKET
static int echo_close(echo_socket_t sock) { return closesocket(sock); }
static int echo_ensure_sockets(void) {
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
#else
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <pthread.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>
typedef int echo_socket_t;
#define ECHO_INVALID_SOCKET (-1)
static int echo_close(echo_socket_t sock) { return close(sock); }
static int echo_ensure_sockets(void) { return 0; }
#endif

static int echo_send_all(echo_socket_t sock, const uint8_t *data, int32_t len) {
  int32_t sent = 0;
  while (sent < len) {
    int flags = 0;
#ifdef MSG_NOSIGNAL
    flags = MSG_NOSIGNAL;
#endif
    int written = (int)send(sock, (const char *)(data + sent), len - sent, flags);
    if (written <= 0) {
      return -1;
    }
    sent += written;
  }
  return 0;
}

static echo_socket_t echo_accept_loop(echo_socket_t server) {
  for (;;) {
    echo_socket_t conn = accept(server, NULL, NULL);
    if (conn == ECHO_INVALID_SOCKET) {
      break;
    }
    uint8_t buffer[4096];
    for (;;) {
      int got = (int)recv(conn, (char *)buffer, sizeof(buffer), 0);
      if (got <= 0) {
        break;
      }
      if (echo_send_all(conn, buffer, got) < 0) {
        break;
      }
    }
    echo_close(conn);
  }
  echo_close(server);
  return 1;
}

#ifdef _WIN32
static DWORD WINAPI echo_thread_entry(LPVOID arg) {
  echo_accept_loop((echo_socket_t)(intptr_t)arg);
  return 0;
}
#else
static void *echo_thread_entry(void *arg) {
  echo_accept_loop((echo_socket_t)(intptr_t)arg);
  return NULL;
}
#endif

/// Start a loopback TCP echo server on a random port and return the port, or
/// -1 on failure.
MOONBIT_FFI_EXPORT
int32_t frost_tcp_start_echo_server(void) {
  if (echo_ensure_sockets() < 0) {
    return -1;
  }
  echo_socket_t server = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (server == ECHO_INVALID_SOCKET) {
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
    echo_close(server);
    return -1;
  }
  if (listen(server, 16) != 0) {
    echo_close(server);
    return -1;
  }
  socklen_t addr_len = sizeof(addr);
  if (getsockname(server, (struct sockaddr *)&addr, &addr_len) != 0) {
    echo_close(server);
    return -1;
  }
#ifdef _WIN32
  HANDLE thread = CreateThread(NULL, 0, echo_thread_entry, (LPVOID)(intptr_t)server, 0, NULL);
  if (thread == NULL) {
    echo_close(server);
    return -1;
  }
  CloseHandle(thread);
#else
  pthread_t thread;
  if (pthread_create(&thread, NULL, echo_thread_entry, (void *)(intptr_t)server) != 0) {
    echo_close(server);
    return -1;
  }
  pthread_detach(thread);
#endif
  return (int32_t)ntohs(addr.sin_port);
}
