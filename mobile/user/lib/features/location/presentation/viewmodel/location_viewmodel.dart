import 'package:flutter/foundation.dart';

import 'package:user/core/network/api_exception.dart';
import 'package:user/features/location/domain/model/location_model.dart';
import 'package:user/features/location/domain/repositories/location_repositories.dart';

class LocationResolverViewModel extends ChangeNotifier {
  LocationResolverViewModel(this._repository);

  final LocationRepository _repository;

  bool _isResolving = false;
  bool _disposed = false;
  String? _errorMessage;
  List<ApiValidationViolation> _violations = const [];

  bool get isResolving => _isResolving;
  String? get errorMessage => _errorMessage;

  List<ApiValidationViolation> get violations => _violations;

  Future<LocationCodeResolution?> resolve(String input) async {
    if (_isResolving || _disposed) return null;

    _isResolving = true;
    _errorMessage = null;
    _violations = const [];
    _notify();

    try {
      return await _repository.resolveCode(input);
    } on ApiException catch (error) {
      _errorMessage = _messageFor(error);
      _violations = error.violations;
      return null;
    } catch (_) {
      _errorMessage = 'Terjadi kesalahan. Silakan coba kembali.';
      return null;
    } finally {
      _isResolving = false;
      _notify();
    }
  }

  void clearError() {
    if (_disposed) return;
    if (_errorMessage == null && _violations.isEmpty) return;

    _errorMessage = null;
    _violations = const [];
    _notify();
  }

  String _messageFor(ApiException error) {
    if (error.statusCode == 429 || error.code == 'TOO_MANY_ATTEMPTS') {
      return 'Terlalu banyak percobaan. Silakan coba lagi setelah beberapa saat.';
    }

    if (error.statusCode == 404) {
      return 'Kode tidak ditemukan, sudah kedaluwarsa, dicabut, atau lokasinya tidak lagi terintegrasi.';
    }

    if (error.statusCode == 400) {
      return 'Kode lokasi belum memenuhi ketentuan.';
    }

    switch (error.type) {
      case ApiFailureType.network:
        return 'Tidak dapat terhubung ke server. Periksa koneksi internet.';

      case ApiFailureType.timeout:
        return 'Server tidak merespons. Silakan coba kembali.';

      case ApiFailureType.invalidResponse:
        return 'Respons server tidak dapat dibaca.';

      case ApiFailureType.server:
        return 'Server gagal memproses kode lokasi.';
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
