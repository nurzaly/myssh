class SshCommand {
  String id;
  String label;
  String command;

  /// Minta pengesahan sebelum jalankan (untuk arahan berisiko).
  bool confirm;

  SshCommand({
    required this.id,
    required this.label,
    required this.command,
    this.confirm = false,
  });

  Map<String, dynamic> toJson() =>
      {'id': id, 'label': label, 'command': command, 'confirm': confirm};

  factory SshCommand.fromJson(Map<String, dynamic> j) => SshCommand(
        id: j['id'],
        label: j['label'],
        command: j['command'],
        confirm: j['confirm'] ?? false,
      );
}

class Server {
  String id;
  String name;
  String host;
  int port;
  String username;
  String? password;
  String? privateKey; // format PEM (OpenSSH / RSA / ED25519)
  String? passphrase;

  /// Cap jari host key yang dipercayai (disimpan kali pertama sambung).
  String? hostFingerprint;
  List<SshCommand> commands;

  Server({
    required this.id,
    required this.name,
    required this.host,
    this.port = 22,
    required this.username,
    this.password,
    this.privateKey,
    this.passphrase,
    this.hostFingerprint,
    List<SshCommand>? commands,
  }) : commands = commands ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'username': username,
        'password': password,
        'privateKey': privateKey,
        'passphrase': passphrase,
        'hostFingerprint': hostFingerprint,
        'commands': commands.map((c) => c.toJson()).toList(),
      };

  factory Server.fromJson(Map<String, dynamic> j) => Server(
        id: j['id'],
        name: j['name'],
        host: j['host'],
        port: j['port'] ?? 22,
        username: j['username'],
        password: j['password'],
        privateKey: j['privateKey'],
        passphrase: j['passphrase'],
        hostFingerprint: j['hostFingerprint'],
        commands: ((j['commands'] ?? []) as List)
            .map((e) => SshCommand.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}
