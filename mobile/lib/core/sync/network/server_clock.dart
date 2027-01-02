/// The server's time as it is heard with every check of the connection. The phones have no internet to set
/// their clock by, and "what changed since" must be asked in the time the server writes.
class ServerClock {
  static Duration _ahead = Duration.zero;

  static void heard(DateTime serverNow, {DateTime? now}) => _ahead = serverNow.difference(now ?? DateTime.now());

  static DateTime now() => DateTime.now().add(_ahead).toUtc();
}
