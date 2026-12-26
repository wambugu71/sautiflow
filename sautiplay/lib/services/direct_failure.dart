import 'dart:async';
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Classification of on-device direct extraction failures.
enum DirectFailureKind {
  /// Dirty IP / bot check / 403 / 429 / login gate — fail fast and trip circuit.
  hardBlock,

  /// Network / TLS / timeout drop — may recover on retry or trip circuit if repeated.
  transient,

  /// Track-specific unavailability (deleted, private, geo-restricted).
  unavailable,
}

/// Returns `true` when [error] indicates an IP-wide block (bot check, login
/// gate, captcha, or HTTP 429) where trying other YouTube API clients on the
/// same IP is pointless and the circuit breaker should fail fast.
///
/// Unlike [classifyDirectFailure], a plain single-client HTTP 403 returns
/// `false` so the client ladder can still try alternate clients (e.g.
/// `androidVr`, `ios`, `tv`) before giving up on the engine.
bool isIpWideBlock(Object error, [String? rawMessage]) {
  if (error is RequestLimitExceededException) {
    return true;
  }

  final msg =
      '${rawMessage ?? ''} ${error.runtimeType} $error'.toLowerCase();
  const ipBlockTokens = [
    'sign in to confirm',
    'not a bot',
    'login_required',
    'confirm your age',
    '429',
    'too many requests',
    'captcha',
  ];
  for (final token in ipBlockTokens) {
    if (msg.contains(token)) {
      return true;
    }
  }
  return false;
}

/// Classifies an extraction error into [DirectFailureKind] for circuit-breaking.
///
/// Understands both raw Dart exceptions and the string error types returned by
/// the native NewPipeExtractor MethodChannel bridge.
DirectFailureKind classifyDirectFailure(Object error, [String? rawMessage]) {
  if (isIpWideBlock(error, rawMessage)) {
    return DirectFailureKind.hardBlock;
  }

  final msg =
      '${rawMessage ?? ''} ${error.runtimeType} $error'.toLowerCase();

  const hardBlockTokens = [
    'returned 403',
    'http 403',
    'status code: 403',
    'recaptchaexception',
    'bot',
  ];
  for (final token in hardBlockTokens) {
    if (msg.contains(token)) {
      return DirectFailureKind.hardBlock;
    }
  }

  if (error is SocketException ||
      error is HandshakeException ||
      error is TimeoutException ||
      error is HttpException) {
    return DirectFailureKind.transient;
  }

  const transientTokens = [
    'networkexception',
    'extractortimeoutexception',
    'extractor_timeout',
    'pluginnotregistered',
    'missingpluginexception',
    'socketexception',
    'handshake',
    'timeout',
    'timed out',
    'connection reset',
    'connection closed',
    'connection refused',
    'failed host lookup',
    'network is unreachable',
  ];
  for (final token in transientTokens) {
    if (msg.contains(token)) {
      return DirectFailureKind.transient;
    }
  }

  return DirectFailureKind.unavailable;
}
