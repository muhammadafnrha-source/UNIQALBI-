// lib/src/utils/result.dart
import '../errors/app_exception.dart';

sealed class Result<T> {
  const Result();
  R when<R>({required R Function(T data) success, required R Function(AppException e) failure}) =>
      this is Success<T> ? success((this as Success<T>).data) : failure((this as Failure<T>).error);
}
class Success<T> extends Result<T> { final T data; const Success(this.data); }
class Failure<T> extends Result<T> { final AppException error; const Failure(this.error); }
