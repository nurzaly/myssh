import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'repo.dart';
import 'ssh_service.dart';

String newId() => DateTime.now().microsecondsSinceEpoch.toString();

/// Arahan contoh yang ditambah automatik untuk server baru.
List<SshCommand> presetCommands() => [
      SshCommand(id: '${newId()}1', label: 'Uptime', command: 'uptime'),
      SshCommand(id: '${newId()}2', label: 'Ruang Disk', command: 'df -h'),
      SshCommand(id: '${newId()}3', label: 'Memori', command: 'free -m'),
      SshCommand(
        id: '${newId()}4',
        label: 'Restart Nginx',
        command: 'sudo systemctl restart nginx && systemctl status nginx --no-pager | head -5',
        confirm: true,
      ),
    ];

// ───────────────────────── Senarai server ─────────────────────────

class ServerListScreen extends StatelessWidget {
  const ServerListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = ServerRepo.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('SSH Butang')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ServerFormScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Server'),
      ),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) {
          if (!repo.loaded) {
            return const Center(child: CircularProgressIndicator());
          }
          if (repo.servers.isEmpty) {
            return const Center(
              child: Text('Belum ada server.\nTekan + untuk tambah.',
                  textAlign: TextAlign.center),
            );
          }
          return ListView.builder(
            itemCount: repo.servers.length,
            itemBuilder: (context, i) {
              final s = repo.servers[i];
              return ListTile(
                leading: const Icon(Icons.dns),
                title: Text(s.name),
                subtitle: Text(
                    '${s.username}@${s.host}:${s.port} • ${s.commands.length} arahan'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => CommandsScreen(serverId: s.id)),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ───────────────────────── Butang arahan ─────────────────────────

class CommandsScreen extends StatelessWidget {
  final String serverId;
  const CommandsScreen({super.key, required this.serverId});

  Future<void> _run(BuildContext context, Server s, SshCommand c) async {
    if (c.confirm) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Jalankan "${c.label}"?'),
          content: Text(c.command,
              style: const TextStyle(fontFamily: 'monospace')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Jalankan')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RunScreen(server: s, command: c)),
    );
  }

  Future<void> _menu(BuildContext context, Server s, SshCommand c) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Edit'),
              onTap: () => Navigator.pop(ctx, 'edit')),
          ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Padam'),
              onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (!context.mounted) return;
    if (action == 'edit') {
      Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => CommandFormScreen(serverId: s.id, command: c)),
      );
    } else if (action == 'delete') {
      s.commands.removeWhere((x) => x.id == c.id);
      await ServerRepo.instance.upsert(s);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ServerRepo.instance;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final s = repo.byId(serverId);
        if (s == null) {
          return const Scaffold(body: Center(child: Text('Server tiada.')));
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(s.name),
            actions: [
              IconButton(
                tooltip: 'Edit server',
                icon: const Icon(Icons.settings),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => ServerFormScreen(server: s)),
                ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => CommandFormScreen(serverId: s.id)),
            ),
            icon: const Icon(Icons.add),
            label: const Text('Arahan'),
          ),
          body: s.commands.isEmpty
              ? const Center(child: Text('Belum ada arahan.'))
              : Column(children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('Tekan untuk jalankan • tekan lama untuk edit',
                        style: TextStyle(fontSize: 12)),
                  ),
                  Expanded(
                    child: GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 200,
                        mainAxisExtent: 90,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: s.commands.length,
                      itemBuilder: (context, i) {
                        final c = s.commands[i];
                        return FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.all(12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16)),
                          ),
                          onPressed: () => _run(context, s, c),
                          onLongPress: () => _menu(context, s, c),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (c.confirm)
                                const Icon(Icons.warning_amber, size: 18),
                              Text(c.label,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600)),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ]),
        );
      },
    );
  }
}

// ───────────────────────── Borang server ─────────────────────────

class ServerFormScreen extends StatefulWidget {
  final Server? server;
  const ServerFormScreen({super.key, this.server});

  @override
  State<ServerFormScreen> createState() => _ServerFormScreenState();
}

class _ServerFormScreenState extends State<ServerFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.server?.name);
  late final _host = TextEditingController(text: widget.server?.host);
  late final _port =
      TextEditingController(text: '${widget.server?.port ?? 22}');
  late final _user = TextEditingController(text: widget.server?.username);
  late final _pass = TextEditingController(text: widget.server?.password);
  late final _key = TextEditingController(text: widget.server?.privateKey);
  late final _phrase =
      TextEditingController(text: widget.server?.passphrase);
  late String? _fingerprint = widget.server?.hostFingerprint;
  bool _showPass = false;

  bool get _editing => widget.server != null;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final old = widget.server;
    final host = _host.text.trim();
    final port = int.parse(_port.text.trim());
    // Host/port berubah → host key lama tidak lagi sah.
    if (old != null && (old.host != host || old.port != port)) {
      _fingerprint = null;
    }
    final s = Server(
      id: old?.id ?? newId(),
      name: _name.text.trim(),
      host: host,
      port: port,
      username: _user.text.trim(),
      password: _pass.text,
      privateKey: _key.text.trim(),
      passphrase: _phrase.text,
      hostFingerprint: _fingerprint,
      commands: old?.commands ?? presetCommands(),
    );
    await ServerRepo.instance.upsert(s);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Padam server ini?'),
        content: const Text('Semua butang arahannya juga akan dipadam.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Padam')),
        ],
      ),
    );
    if (ok != true) return;
    await ServerRepo.instance.remove(widget.server!.id);
    if (mounted) Navigator.popUntil(context, (r) => r.isFirst);
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit Server' : 'Server Baru'),
        actions: [
          if (_editing)
            IconButton(
                icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: 'Nama (cth: VPS SandakanKini)'),
              validator: _required,
            ),
            Row(children: [
              Expanded(
                flex: 3,
                child: TextFormField(
                  controller: _host,
                  decoration:
                      const InputDecoration(labelText: 'Host / IP'),
                  keyboardType: TextInputType.url,
                  validator: _required,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _port,
                  decoration: const InputDecoration(labelText: 'Port'),
                  keyboardType: TextInputType.number,
                  validator: (v) =>
                      int.tryParse(v ?? '') == null ? 'Tak sah' : null,
                ),
              ),
            ]),
            TextFormField(
              controller: _user,
              decoration: const InputDecoration(labelText: 'Username'),
              validator: _required,
            ),
            const SizedBox(height: 24),
            Text('Login (isi password ATAU private key)',
                style: Theme.of(context).textTheme.titleSmall),
            TextFormField(
              controller: _pass,
              obscureText: !_showPass,
              decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                  icon: Icon(
                      _showPass ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _showPass = !_showPass),
                ),
              ),
              validator: (v) => (v ?? '').isEmpty && _key.text.trim().isEmpty
                  ? 'Isi password atau private key'
                  : null,
            ),
            TextFormField(
              controller: _key,
              minLines: 3,
              maxLines: 8,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(
                labelText: 'Private key (PEM)',
                hintText: '-----BEGIN OPENSSH PRIVATE KEY-----\n...',
              ),
            ),
            TextFormField(
              controller: _phrase,
              obscureText: true,
              decoration: const InputDecoration(
                  labelText: 'Passphrase key (jika ada)'),
            ),
            if (_editing) ...[
              const SizedBox(height: 24),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Host key dipercayai'),
                subtitle: Text(_fingerprint ?? 'Belum disimpan',
                    style: const TextStyle(
                        fontFamily: 'monospace', fontSize: 11)),
                trailing: TextButton(
                  onPressed: _fingerprint == null
                      ? null
                      : () => setState(() => _fingerprint = null),
                  child: const Text('Reset host key'),
                ),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Borang arahan ─────────────────────────

class CommandFormScreen extends StatefulWidget {
  final String serverId;
  final SshCommand? command;
  const CommandFormScreen({super.key, required this.serverId, this.command});

  @override
  State<CommandFormScreen> createState() => _CommandFormScreenState();
}

class _CommandFormScreenState extends State<CommandFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.command?.label);
  late final _cmd = TextEditingController(text: widget.command?.command);
  late bool _confirm = widget.command?.confirm ?? false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = ServerRepo.instance.byId(widget.serverId);
    if (s == null) return;
    final existing = widget.command;
    if (existing != null) {
      existing
        ..label = _label.text.trim()
        ..command = _cmd.text.trim()
        ..confirm = _confirm;
    } else {
      s.commands.add(SshCommand(
        id: newId(),
        label: _label.text.trim(),
        command: _cmd.text.trim(),
        confirm: _confirm,
      ));
    }
    await ServerRepo.instance.upsert(s);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    String? req(String? v) =>
        (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null;
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.command == null ? 'Arahan Baru' : 'Edit Arahan')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _label,
              decoration: const InputDecoration(
                  labelText: 'Label butang (cth: Deploy)'),
              validator: req,
            ),
            TextFormField(
              controller: _cmd,
              minLines: 3,
              maxLines: 10,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: const InputDecoration(
                labelText: 'Arahan',
                hintText: 'cd /var/www/app && git pull && php artisan migrate --force',
              ),
              validator: req,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Minta pengesahan sebelum jalan'),
              subtitle: const Text('Untuk arahan berisiko (restart, delete, deploy)'),
              value: _confirm,
              onChanged: (v) => setState(() => _confirm = v),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Skrin output ─────────────────────────

class RunScreen extends StatefulWidget {
  final Server server;
  final SshCommand command;
  const RunScreen({super.key, required this.server, required this.command});

  @override
  State<RunScreen> createState() => _RunScreenState();
}

class _RunScreenState extends State<RunScreen> {
  final _out = StringBuffer();
  final _scroll = ScrollController();
  bool _running = false;
  int? _exit;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _start() async {
    setState(() {
      _out.clear();
      _running = true;
      _exit = null;
      _error = null;
    });
    try {
      final code = await SshService.run(
        server: widget.server,
        command: widget.command.command,
        onOutput: (t) {
          if (!mounted) return;
          setState(() => _out.write(t));
          _scrollDown();
        },
        onTrustHost: (fp) async {
          widget.server.hostFingerprint = fp;
          await ServerRepo.instance.upsert(widget.server);
        },
      );
      if (mounted) setState(() => _exit = code);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final String status;
    final Color color;
    if (_running) {
      status = 'Menjalankan…';
      color = scheme.primary;
    } else if (_error != null) {
      status = 'Ralat';
      color = scheme.error;
    } else if (_exit == 0) {
      status = '✓ Selesai (exit 0)';
      color = Colors.green;
    } else {
      status = 'Tamat (exit ${_exit ?? '-'})';
      color = Colors.orange;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.command.label),
        actions: [
          IconButton(
            tooltip: 'Salin output',
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _out.toString()));
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Output disalin')));
            },
          ),
          IconButton(
            tooltip: 'Jalankan semula',
            icon: const Icon(Icons.refresh),
            onPressed: _running ? null : _start,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_running) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(status,
                    style:
                        TextStyle(color: color, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text('${widget.server.username}@${widget.server.host}\$ ${widget.command.command}',
                    style: const TextStyle(
                        fontFamily: 'monospace', fontSize: 12)),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: TextStyle(color: scheme.error)),
                ],
              ],
            ),
          ),
          Expanded(
            child: Container(
              color: Colors.black,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.all(12),
                child: SelectableText(
                  _out.isEmpty && !_running ? '(tiada output)' : _out.toString(),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    color: Color(0xFFB5F5B5),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
