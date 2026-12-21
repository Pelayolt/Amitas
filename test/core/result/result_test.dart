import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:test/test.dart';

void main() {
  group('Result', () {
    test('Success exposes value and functional combinators', () {
      const Result<int, Failure> result = Success(42);

      expect(result.isSuccess, isTrue);
      expect(result.isFailure, isFalse);
      expect(result.valueOrNull, 42);
      expect(result.failureOrNull, isNull);
      expect(result.getOrElse((_) => 0), 42);

      final mapped = result.map((value) => value * 2);
      expect(mapped, const Success<int, Failure>(84));

      final chained = result.flatMap(
        (value) => Success<String, Failure>('val:$value'),
      );
      expect(chained, const Success<String, Failure>('val:42'));

      final folded = result.fold(
        onSuccess: (value) => 'ok:$value',
        onFailure: (failure) => 'err:${failure.code}',
      );
      expect(folded, 'ok:42');
    });

    test('Err exposes typed failure and short-circuits combinators', () {
      const failure = ValidationFailure(
        message: 'Precio inválido',
        code: 'invalid_price',
      );
      const Result<int, Failure> result = Err(failure);

      expect(result.isSuccess, isFalse);
      expect(result.isFailure, isTrue);
      expect(result.valueOrNull, isNull);
      expect(result.failureOrNull, failure);
      expect(result.getOrElse((_) => -1), -1);

      var mapCalled = false;
      final mapped = result.map((value) {
        mapCalled = true;
        return value * 2;
      });
      expect(mapCalled, isFalse);
      expect(mapped, const Err<int, Failure>(failure));

      final remappedFailure = result.mapFailure(
        (f) => DomainFailure(message: f.message, code: 'wrapped_${f.code}'),
      );
      expect(
        remappedFailure,
        const Err<int, DomainFailure>(
          DomainFailure(
            message: 'Precio inválido',
            code: 'wrapped_invalid_price',
          ),
        ),
      );
    });

    test('Failure sealed hierarchy supports exhaustive switch', () {
      final failures = <Failure>[
        const ValidationFailure(message: 'v'),
        const DomainFailure.billLocked(),
        const OcrFailure(message: 'o'),
        const StorageFailure(message: 's'),
        const P2pFailure(message: 'p'),
        const ExportFailure(message: 'e'),
      ];

      final labels = [
        for (final failure in failures)
          switch (failure) {
            ValidationFailure() => 'validation',
            DomainFailure() => 'domain',
            OcrFailure() => 'ocr',
            StorageFailure() => 'storage',
            P2pFailure() => 'p2p',
            ExportFailure() => 'export',
          },
      ];

      expect(
        labels,
        ['validation', 'domain', 'ocr', 'storage', 'p2p', 'export'],
      );
    });
  });
}
