import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const securityChannel = MethodChannel('dev.localfinance.accounting/security');
final nativePrivacyProvider = Provider<bool>((ref) => false);

typedef PrivacyState = ({
  bool enabled,
  bool hidden,
  bool secure,
  bool biometric,
  bool biometricAvailable,
  bool automatic,
  bool locked,
});

final privacyControllerProvider =
    AsyncNotifierProvider<PrivacyController, PrivacyState>(
      PrivacyController.new,
    );

class PrivacyController extends AsyncNotifier<PrivacyState> {
  static const defaults = (
    enabled: false,
    hidden: false,
    secure: false,
    biometric: false,
    biometricAvailable: false,
    automatic: false,
    locked: false,
  );

  int _generation = 0;

  @override
  Future<PrivacyState> build() async {
    if (!ref.watch(nativePrivacyProvider)) return defaults;
    return _read(locked: true);
  }

  Future<PrivacyState> _read({required bool locked}) async {
    final settings = await securityChannel.invokeMapMethod<String, bool>(
      'state',
    );
    if (settings == null) throw StateError('Missing device security policy');
    return (
      enabled: settings['enabled'] == true,
      hidden: settings['hidden'] == true,
      secure: settings['secure'] == true,
      biometric: settings['biometric'] == true,
      biometricAvailable: settings['biometricAvailable'] == true,
      automatic: settings['automatic'] == true,
      locked: locked && settings['enabled'] == true,
    );
  }

  void lock() {
    _generation++;
    final current = state.value;
    if (current != null && current.enabled) _setLocked(current, true);
  }

  void _setLocked(PrivacyState current, bool locked) {
    state = AsyncData((
      enabled: current.enabled,
      hidden: current.hidden,
      secure: current.secure,
      biometric: current.biometric,
      biometricAvailable: current.biometricAvailable,
      automatic: current.automatic,
      locked: locked,
    ));
  }

  Future<int> unlock(String password) async {
    final generation = _generation;
    final answer =
        await securityChannel.invokeMethod<int>('verify', {
          'current': password,
        }) ??
        0;
    final current = state.value;
    if (answer == 1 && current != null && generation == _generation) {
      _setLocked(current, false);
    }
    return answer;
  }

  Future<bool> biometric(String title, String cancel) async {
    final generation = _generation;
    final approved =
        await securityChannel.invokeMethod<bool>('biometric', {
          'title': title,
          'cancel': cancel,
        }) ??
        false;
    final current = state.value;
    if (approved && current != null && generation == _generation) {
      _setLocked(current, false);
    }
    return approved;
  }

  Future<void> configure({required bool hidden, required bool secure}) async {
    await securityChannel.invokeMethod<void>('privacy', {
      'hidden': hidden,
      'secure': secure,
    });
    await refresh();
  }

  Future<void> setPassword(String current, String? password) async {
    await _authenticated('setPassword', {
      'current': current,
      'password': password,
    });
  }

  Future<void> setBiometric(String current, bool enabled) async {
    await _authenticated('setBiometric', {
      'current': current,
      'enabled': enabled,
    });
  }

  Future<void> _authenticated(String method, Map<String, Object?> args) async {
    final result = await securityChannel.invokeMethod<int>(method, args) ?? 0;
    if (result != 1) throw PrivacyAuthentication(result);
    await refresh();
  }

  Future<void> setAutomatic({required bool enabled, String? password}) async {
    await securityChannel.invokeMethod<void>('setAutomatic', {
      'enabled': enabled,
      'password': password,
    });
    await refresh();
  }

  Future<void> refresh() async {
    final generation = _generation;
    final updated = await _read(locked: state.value?.locked ?? true);
    state = AsyncData(updated);
    if (updated.enabled && generation != _generation) lock();
  }
}

class PrivacyAuthentication implements Exception {
  const PrivacyAuthentication(this.result);
  final int result;
}

class PrivacyInput implements Exception {
  const PrivacyInput(this.message);
  final String message;
}
