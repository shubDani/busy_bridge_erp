// Token bucket rate limiter for Supabase API calls
// Prevents 429 rate limit errors during burst sync operations

import 'dart:async';
import 'package:flutter/foundation.dart';

/// Token bucket implementation for rate limiting
class TokenBucket {
  final int capacity;
  final double refillRate; // tokens per second
  int _tokens;
  DateTime _lastRefill;

  TokenBucket({
    required this.capacity,
    required this.refillRate,
  }) : _tokens = capacity,
       _lastRefill = DateTime.now();

  /// Attempts to acquire a token, returns true if successful
  Future<bool> tryAcquire() async {
    _refill();
    if (_tokens > 0) {
      _tokens--;
      return true;
    }
    return false;
  }

  /// Waits until a token is available and acquires it
  Future<void> acquire() async {
    while (true) {
      if (await tryAcquire()) return;
      await Future.delayed(const Duration(milliseconds: 10));
    }
  }

  /// Refills tokens based on elapsed time
  void _refill() {
    final now = DateTime.now();
    final elapsedSeconds = now.difference(_lastRefill).inMilliseconds / 1000.0;
    final tokensToAdd = (elapsedSeconds * refillRate).floor();
    if (tokensToAdd > 0) {
      _tokens = (_tokens + tokensToAdd).clamp(0, capacity);
      _lastRefill = now;
    }
  }

  int get availableTokens => _tokens;
}

/// Rate limiter wrapper with optional timeout
class RateLimiter {
  final TokenBucket _bucket;

  RateLimiter({required this._bucket});

  /// Executes operation with rate limiting
  Future<T> withRateLimit<T>(Future<T> Function() operation, {Duration? timeout}) async {
    await _bucket.acquire();
    if (timeout != null) {
      return await operation().timeout(timeout);
    }
    return await operation();
  }

  /// Executes operation with rate limiting, returns null on timeout
  Future<T?> withRateLimitOrNull<T>(Future<T> Function() operation, {Duration timeout = const Duration(seconds: 30)}) async {
    await _bucket.acquire();
    try {
      return await operation().timeout(timeout);
    } on TimeoutException {
      debugPrint('RateLimiter: Operation timed out after ${timeout.inSeconds}s');
      return null;
    }
  }

  static RateLimiter createSupabaseLimiter() {
    return RateLimiter(bucket: TokenBucket(capacity: 100, refillRate: 100));
  }
}