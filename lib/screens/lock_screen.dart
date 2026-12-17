import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../lock.dart';
import 'setup_screen.dart';

/// Retient le bouton retour tant que le verrou couvre l'appli. À inscrire
/// avant `MaterialApp`, sinon le `Navigator` est servi le premier.
class LockBack with WidgetsBindingObserver {
  bool Function()? locked;

  @override
  Future<bool> didPopRoute() async => locked?.call() ?? true;
}

/// Pose le verrou au-dessus de [child], le `Navigator` : il reste monté, hors
/// écran et sans focus, et une saisie en cours est conservée.
class LockGate extends StatefulWidget {
  const LockGate({
    super.key,
    required this.device,
    required this.back,
    required this.child,
  });

  final Device device;
  final LockBack back;
  final Widget child;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  /// `null` tant que l'état du verrou n'est pas lu : rien n'est montré.
  bool? _locked;

  /// L'appli n'est construite qu'au premier déverrouillage : avant, rien n'est
  /// lu, et ses `autofocus` jouent une fois visibles.
  bool _built = false;

  /// Dernier état lu du réglage, pour décider au retour sans attendre.
  bool _enabled = false;

  Device get _device => widget.device;

  late final AppLifecycleListener _lifecycle;
  Timer? _tick;

  /// PC : 5 minutes sans activité.
  late LockTimer _idle = _newIdle();

  /// Android : départ en arrière-plan, et si le verrou était actif alors.
  LockTimer? _away;
  DateTime? _awaySince;
  bool _awayLocks = false;

  /// Focus à rendre après le déverrouillage.
  FocusNode? _focus;

  LockTimer _newIdle() =>
      LockTimer(delay: const Duration(minutes: 5), now: _device.now);

  @override
  void initState() {
    super.initState();
    widget.back.locked = () => _locked != false;
    _start();
    _lifecycle = AppLifecycleListener(onStateChange: _changed);
    HardwareKeyboard.instance.addHandler(_key);
    if (!_device.systemAuth) {
      _tick = Timer.periodic(const Duration(seconds: 10), (_) => _checkIdle());
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    HardwareKeyboard.instance.removeHandler(_key);
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    bool on;
    try {
      on = await _device.lockEnabled();
    } catch (_) {
      // État inconnu : verrouillé plutôt qu'ouvert.
      on = true;
    }
    try {
      await _device.setSecureScreen(on);
    } catch (e) {
      // Ne dit rien du verrou : ne change pas la décision.
      debugPrint('Écran sécurisé indisponible : $e');
    }
    _enabled = on;
    if (mounted) {
      setState(() {
        _locked = on;
        _built = !on;
      });
    }
  }

  Future<void> _lockIfEnabled() async {
    if (_locked != false) return;
    bool on;
    try {
      on = _enabled = await _device.lockEnabled();
    } catch (_) {
      on = true;
    }
    if (on) _lockNow();
  }

  /// Les images sont suspendues en arrière-plan : en forcer une pour poser ou
  /// retirer le masque.
  void _redraw() {
    setState(() {});
    WidgetsBinding.instance.scheduleForcedFrame();
  }

  void _lockNow() {
    if (!mounted || _locked != false) return;
    _focus = FocusManager.instance.primaryFocus;
    setState(() => _locked = true);
  }

  void _unlocked() {
    // L'ancienne échéance reste expirée.
    _idle = _newIdle();
    setState(() {
      _locked = false;
      _built = true;
    });
    final focus = _focus;
    _focus = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (focus?.context != null) focus!.requestFocus();
    });
  }

  bool _key(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    _idle.touch();
    if (event.logicalKey == LogicalKeyboardKey.keyL &&
        HardwareKeyboard.instance.isControlPressed) {
      _lockIfEnabled();
      return true;
    }
    return false;
  }

  void _checkIdle() {
    if (!_idle.expired) return;
    _idle = _newIdle();
    _lockIfEnabled();
  }

  void _changed(AppLifecycleState state) {
    if (!_device.systemAuth) return;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      if (_away != null) return;
      _awaySince = _device.now();
      _away = LockTimer(delay: const Duration(minutes: 1), now: _device.now);
      // Décidé maintenant, relu en arrière-plan : au retour, verrouiller sans
      // attendre une image.
      _awayLocks = _enabled || _locked != false;
      _redraw();
      _device.lockEnabled().then((on) {
        _awayLocks = _enabled = on;
        if (mounted && _away != null) _redraw();
      }, onError: (_) {});
    } else if (state == AppLifecycleState.resumed) {
      final away = _away;
      _away = null;
      setState(() {});
      if (away == null || !_awayLocks || !away.expired) return;
      // Le code du téléphone, demandé par l'appli, a causé ce départ.
      final auth = _device.authenticatedAt;
      if (auth != null && !auth.isBefore(_awaySince!)) return;
      _lockNow();
    }
  }

  void _touch(PointerEvent _) => _idle.touch();

  @override
  Widget build(BuildContext context) {
    final locked = _locked;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _touch,
      onPointerHover: _touch,
      onPointerSignal: _touch,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_built)
            ExcludeFocus(
              excluding: locked != false,
              child: Offstage(offstage: locked != false, child: widget.child),
            ),
          if (locked == true)
            LockScreen(device: _device, onUnlock: _unlocked)
          else if (locked == null)
            ColoredBox(color: Theme.of(context).colorScheme.surface),
          // Au retour, rien du journal avant d'avoir décidé.
          if (_away != null && _awayLocks)
            ColoredBox(
              key: const Key('cache'),
              color: Theme.of(context).colorScheme.surface,
            ),
        ],
      ),
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.device, required this.onUnlock});

  final Device device;
  final VoidCallback onUnlock;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _code = TextEditingController();
  final _field = FocusNode();
  bool _busy = false;
  String? _message;

  /// Android : le téléphone n'a plus de verrouillage d'écran.
  bool _noSystemLock = false;

  Device get _device => widget.device;

  @override
  void initState() {
    super.initState();
    // Une fois par verrouillage : après un refus, le bouton redemande.
    if (_device.systemAuth) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _field.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    var ok = false, noLock = false;
    String? message;
    try {
      if (!_device.systemAuth) {
        ok = await _device.checkCode(_code.text);
        if (!ok) message = 'Code incorrect.';
      } else if (!await _device.canAuthenticate()) {
        noLock = true;
      } else {
        ok = await _device.authenticate();
        if (!ok) message = 'Non déverrouillé.';
      }
    } catch (e) {
      message = 'Déverrouillage impossible : $e';
    }
    if (!mounted) return;
    if (ok) return widget.onUnlock();
    _code.clear();
    setState(() {
      _busy = false;
      _message = message;
      _noSystemLock = noLock;
    });
    _field.requestFocus();
  }

  /// Sans verrouillage du téléphone, le verrou n'a plus rien pour vérifier :
  /// l'auteur décide, plutôt que d'être bloqué ou ouvert en silence.
  Future<void> _disable() async {
    try {
      await _device.setLockEnabled(false);
    } catch (e) {
      if (mounted) setState(() => _message = 'Échec : $e');
      return;
    }
    try {
      await _device.setSecureScreen(false);
    } catch (e) {
      // Le verrou est déjà désactivé : ne pas retenir l'auteur.
      debugPrint('Écran sécurisé indisponible : $e');
    }
    if (mounted) widget.onUnlock();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = _message;
    // Sans Scaffold : les messages de l'appli n'y apparaissent pas.
    return Overlay.wrap(
      child: Material(
        color: theme.colorScheme.surface,
        // Échap n'a rien à fermer ici, hors du Navigator.
        child: Actions(
          actions: {DismissIntent: DoNothingAction()},
          child: FocusScope(
            autofocus: true,
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Column(
                      spacing: 16,
                      children: [
                        Icon(
                          Icons.lock_outline,
                          size: 48,
                          color: theme.colorScheme.primary,
                        ),
                        Semantics(
                          header: true,
                          child: Text(
                            'MyDiary est verrouillé',
                            style: theme.textTheme.headlineSmall,
                            textAlign: TextAlign.center,
                          ),
                        ),
                        if (_busy)
                          const LinearProgressIndicator(
                            semanticsLabel: 'Vérification',
                          ),
                        if (_noSystemLock) ...[
                          const Text(
                            'Le téléphone n\'a plus de verrouillage d\'écran : '
                            'MyDiary ne peut plus vérifier qui l\'ouvre. '
                            'Rétablissez un code dans les réglages du téléphone '
                            'puis réessayez, ou désactivez le verrou.',
                            textAlign: TextAlign.center,
                          ),
                          OutlinedButton(
                            onPressed: _disable,
                            child: const Text('Désactiver le verrou'),
                          ),
                        ],
                        if (!_device.systemAuth)
                          TextField(
                            controller: _code,
                            focusNode: _field,
                            autofocus: true,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Code',
                            ),
                            onSubmitted: (_) => _unlock(),
                          ),
                        FilledButton(
                          autofocus: _device.systemAuth,
                          onPressed: _unlock,
                          child: const Text('Déverrouiller'),
                        ),
                        if (message != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(message, textAlign: TextAlign.center),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
