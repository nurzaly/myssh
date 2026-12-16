import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'repo.dart';
import 'ssh_service.dart';

String newId() => DateTime.now().microsecondsSinceEpoch.toString();

/// Simpan ke repo; jika gagal, tunjuk mesej dan pulangkan false.
Future<bool> _trySave(BuildContext context, Future<void> Function() op) async {
  try {
    await op();
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Gagal simpan: $e')));
    }
    return false;
  }
}

Future<bool> _confirm(BuildContext context,
    {required String title, String? body, required String action}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: body == null ? null : Text(body),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ),
  );
  return ok == true;
}

/// Saiz maksimum output yang disimpan/dipapar (aksara).
const maxOutputChars = 200 * 1024;

/// Simpan hanya [max] aksara terakhir [text], dipotong pada permulaan baris
/// jika boleh. Pulangkan null jika tidak perlu dipotong.
String? keepTail(String text, int max) {
  if (text.length <= max) return null;
  var start = text.length - max;
  final nl = text.indexOf('\n', start);
  if (nl >= 0 && nl < text.length - 1) start = nl + 1;
  return text.substring(start);
}

/// Pengesah port: nombor bulat 1–65535.
String? validatePort(String? v) {
  final p = int.tryParse((v ?? '').trim());
  return (p == null || p < 1 || p > 65535) ? 'Port 1–65535' : null;
}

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

  Future<void> _reset(BuildContext context) async {
    final ok = await _confirm(
      context,
      title: 'Padam semua data?',
      body: 'Data tersimpan tidak dapat dibaca (contohnya selepas pindah '
          'telefon). Semua server dan arahan akan dipadam dan anda perlu '
          'menambahnya semula.',
      action: 'Padam semua',
    );
    if (ok) await ServerRepo.instance.resetStorage();
  }

  Widget _errorView(BuildContext context, ServerRepo repo) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.error_outline,
              size: 48, color: Theme.of(context).colorScheme.error),
          const SizedBox(height: 12),
          const Text('Data tersimpan tidak dapat dibaca.',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(repo.loadError!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: repo.load,
            icon: const Icon(Icons.refresh),
            label: const Text('Cuba lagi'),
          ),
          TextButton(
            onPressed: () => _reset(context),
            child: const Text('Padam semua data & mula semula'),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ServerRepo.instance;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('SSH Butang')),
        floatingActionButton: !repo.loaded || repo.loadError != null
            ? null
            : FloatingActionButton.extended(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ServerFormScreen()),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Server'),
              ),
        body: Builder(builder: (context) {
          if (!repo.loaded) {
            return const Center(child: CircularProgressIndicator());
          }
          if (repo.loadError != null) return _errorView(context, repo);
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
        }),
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
      final ok = await _confirm(context,
          title: 'Jalankan "${c.label}"?',
          body: c.command,
          action: 'Jalankan');
      if (!ok) return;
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
      final ok = await _confirm(context,
          title: 'Padam butang "${c.label}"?', action: 'Padam');
      if (!ok || !context.mounted) return;
      final i = s.commands.indexWhere((x) => x.id == c.id);
      if (i < 0) return;
      s.commands.removeAt(i);
      final saved =
          await _trySave(context, () => ServerRepo.instance.upsert(s));
      if (!saved) s.commands.insert(i, c);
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

  /// Elak simpan/padam dua kali jika butang ditekan berulang kali.
  bool _busy = false;

  bool get _editing => widget.server != null;

  @override
  void dispose() {
    for (final c in [_name, _host, _port, _user, _pass, _key, _phrase]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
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
    setState(() => _busy = true);
    final ok = await _trySave(context, () => ServerRepo.instance.upsert(s));
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final ok = await _confirm(context,
        title: 'Padam server ini?',
        body: 'Semua butang arahannya juga akan dipadam.',
        action: 'Padam');
    if (!ok || !mounted || _busy) return;
    setState(() => _busy = true);
    final done = await _trySave(
        context, () => ServerRepo.instance.remove(widget.server!.id));
    if (!mounted) return;
    if (done) {
      Navigator.popUntil(context, (r) => r.isFirst);
    } else {
      setState(() => _busy = false);
    }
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
                tooltip: 'Padam server',
                icon: const Icon(Icons.delete_outline),
                onPressed: _busy ? null : _delete),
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
                  validator: validatePort,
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
              onPressed: _busy ? null : _save,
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
  late bool _needConfirm = widget.command?.confirm ?? false;
  bool _busy = false;

  @override
  void dispose() {
    _label.dispose();
    _cmd.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    final s = ServerRepo.instance.byId(widget.serverId);
    if (s == null) return;
    final updated = SshCommand(
      id: widget.command?.id ?? newId(),
      label: _label.text.trim(),
      command: _cmd.text.trim(),
      confirm: _needConfirm,
    );
    final before = List<SshCommand>.of(s.commands);
    final i = s.commands.indexWhere((x) => x.id == updated.id);
    if (i >= 0) {
      s.commands[i] = updated;
    } else {
      s.commands.add(updated);
    }
    setState(() => _busy = true);
    final ok = await _trySave(context, () => ServerRepo.instance.upsert(s));
    if (!ok) {
      s.commands
        ..clear()
        ..addAll(before);
      if (mounted) setState(() => _busy = false);
      return;
    }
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
              value: _needConfirm,
              onChanged: (v) => setState(() => _needConfirm = v),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _busy ? null : _save,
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
  /// Output yang dipapar (maksimum [maxOutputChars]).
  String _out = '';

  /// Output yang belum dipapar — dikumpul dan dipapar setiap 100 ms supaya
  /// UI tidak dibina semula untuk setiap kepingan kecil.
  final _pending = StringBuffer();
  Timer? _flushTimer;
  bool _truncated = false;
  final _scroll = ScrollController();
  bool _running = false;
  bool _stopped = false;
  SshExit? _exit;
  String? _error;
  SshRun? _run;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    // Keluar dari skrin → hentikan arahan dan tutup sambungan.
    _run?.cancel();
    _flushTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _stop() {
    _run?.cancel();
  }

  Future<bool> _askTrustHost(String fp) async {
    if (!mounted) return false;
    final s = widget.server;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Server baru — percayai host key?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${s.host}:${s.port}'),
            const SizedBox(height: 8),
            const Text('Cap jari:'),
            SelectableText(fp,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
            const SizedBox(height: 8),
            const Text(
              'Bandingkan dengan output arahan ini di server:\n'
              'for f in /etc/ssh/ssh_host_*_key.pub; do ssh-keygen -lf \$f; done',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Tolak')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Percaya')),
        ],
      ),
    );
    if (ok != true) return false;
    final previous = s.hostFingerprint;
    s.hostFingerprint = fp;
    try {
      await ServerRepo.instance.upsert(s);
    } catch (e) {
      // Gagal simpan: masih boleh sambung kali ini, tapi akan ditanya lagi.
      s.hostFingerprint = previous;
    }
    return true;
  }

  /// Pengguna berada di (atau hampir) bahagian bawah output?
  bool get _atBottom =>
      !_scroll.hasClients || _scroll.position.extentAfter < 48;

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  void _onOutput(String text) {
    _pending.write(text);
    _flushTimer ??= Timer(const Duration(milliseconds: 100), _flush);
  }

  /// Pindah output tertangguh ke skrin. Auto-scroll hanya jika pengguna
  /// memang di bahagian bawah (supaya boleh tatal ke atas untuk membaca).
  void _flush() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (!mounted || _pending.isEmpty) return;
    final follow = _atBottom;
    setState(() {
      final all = _out + _pending.toString();
      _pending.clear();
      final tail = keepTail(all, maxOutputChars);
      if (tail != null) _truncated = true;
      _out = tail ?? all;
    });
    if (follow) _scrollDown();
  }

  Future<void> _start() async {
    final run = SshRun();
    _run = run;
    _flushTimer?.cancel();
    _flushTimer = null;
    _pending.clear();
    setState(() {
      _out = '';
      _truncated = false;
      _running = true;
      _stopped = false;
      _exit = null;
      _error = null;
    });
    try {
      final result = await SshService.run(
        server: widget.server,
        command: widget.command.command,
        handle: run,
        onOutput: _onOutput,
        onTrustHost: _askTrustHost,
      );
      if (mounted) setState(() => _exit = result);
    } on SshCancelled {
      if (mounted) setState(() => _stopped = true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      _flush(); // papar baki output sebelum status akhir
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
    } else if (_stopped) {
      status = '■ Dihentikan';
      color = Colors.orange;
    } else if (_error != null) {
      status = 'Ralat';
      color = scheme.error;
    } else if (_exit?.code == 0) {
      status = '✓ Selesai (exit 0)';
      color = Colors.green;
    } else if (_exit?.signal != null) {
      status = 'Tamat (isyarat ${_exit!.signal})';
      color = Colors.orange;
    } else {
      status = 'Tamat (exit ${_exit?.code ?? '-'})';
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
              Clipboard.setData(ClipboardData(text: _out));
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Output disalin')));
            },
          ),
          if (_running)
            IconButton(
              tooltip: 'Henti',
              icon: const Icon(Icons.stop_circle_outlined),
              onPressed: _stop,
            )
          else
            IconButton(
              tooltip: 'Jalankan semula',
              icon: const Icon(Icons.refresh),
              onPressed: _start,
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
                if (_truncated) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Output panjang — hanya ${maxOutputChars ~/ 1024} KB '
                    'terakhir dipapar.',
                    style: TextStyle(fontSize: 12, color: scheme.outline),
                  ),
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
                  _out.isEmpty && !_running ? '(tiada output)' : _out,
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
