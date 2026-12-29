[CCode (cname = "SOL_SOCKET", cheader_filename = "sys/socket.h")]
internal extern const int R2V_SOL_SOCKET;

[CCode (cname = "SO_REUSEADDR", cheader_filename = "sys/socket.h")]
internal extern const int R2V_SO_REUSEADDR;

[CCode (cname = "SO_REUSEPORT", cheader_filename = "sys/socket.h")]
internal extern const int R2V_SO_REUSEPORT;

[CCode (cname = "bind", cheader_filename = "sys/socket.h")]
internal extern int r2v_c_bind (int sockfd, void* addr, Posix.socklen_t addrlen);

namespace Ruby.WEBrick {
  public class NativeSocket : GLib.Object {
    public static GLib.Socket create_reuseport (string addr_str, int64 port_num) throws GLib.Error {
      int fd = Posix.socket (Posix.AF_INET, Posix.SOCK_STREAM, Posix.IPProto.TCP);
      if (fd < 0) {
        throw new GLib.IOError.FAILED ("socket() failed");
      }

      int optval = 1;
      Posix.setsockopt (fd, R2V_SOL_SOCKET, R2V_SO_REUSEADDR, &optval, (Posix.socklen_t) sizeof (int));
      Posix.setsockopt (fd, R2V_SOL_SOCKET, R2V_SO_REUSEPORT, &optval, (Posix.socklen_t) sizeof (int));

      var sockaddr = Posix.SockAddrIn ();
      sockaddr.sin_family = Posix.AF_INET;
      sockaddr.sin_port = Posix.htons ((uint16) port_num);
      Posix.inet_pton (Posix.AF_INET, addr_str, &sockaddr.sin_addr);

      if (r2v_c_bind (fd, &sockaddr, (Posix.socklen_t) sizeof (Posix.SockAddrIn)) < 0) {
        Posix.close (fd);
        throw new GLib.IOError.ADDRESS_IN_USE ("bind() failed: %s", Posix.strerror (Posix.errno));
      }

      if (Posix.listen (fd, 128) < 0) {
        Posix.close (fd);
        throw new GLib.IOError.FAILED ("listen() failed");
      }

      return new GLib.Socket.from_fd (fd);
    }
  }
}
