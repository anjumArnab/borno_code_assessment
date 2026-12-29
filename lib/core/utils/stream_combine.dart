import 'dart:async';

Stream<R> _combineLatest<A, R>(List<Stream<A>> streams, R Function(List<A>) combine) {
  late StreamController<R> controller;
  final latest = List<A?>.filled(streams.length, null);
  final hasValue = List<bool>.filled(streams.length, false);
  final subscriptions = <StreamSubscription<A>>[];

  controller = StreamController<R>(
    onListen: () {
      for (var i = 0; i < streams.length; i++) {
        final index = i;
        subscriptions.add(
          streams[index].listen(
            (value) {
              latest[index] = value;
              hasValue[index] = true;
              if (hasValue.every((has) => has)) {
                controller.add(
                  combine(List<A>.generate(streams.length, (j) => latest[j] as A)),
                );
              }
            },
            onError: controller.addError,
          ),
        );
      }
    },
    onPause: () {
      for (final subscription in subscriptions) {
        subscription.pause();
      }
    },
    onResume: () {
      for (final subscription in subscriptions) {
        subscription.resume();
      }
    },
    onCancel: () async {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
    },
  );

  return controller.stream;
}

Stream<R> combineLatest2<A, B, R>(
  Stream<A> a,
  Stream<B> b,
  R Function(A, B) combine,
) {
  return _combineLatest<Object?, R>(
    [a, b],
    (values) => combine(values[0] as A, values[1] as B),
  );
}

Stream<R> combineLatest3<A, B, C, R>(
  Stream<A> a,
  Stream<B> b,
  Stream<C> c,
  R Function(A, B, C) combine,
) {
  return _combineLatest<Object?, R>(
    [a, b, c],
    (values) => combine(values[0] as A, values[1] as B, values[2] as C),
  );
}

Stream<R> combineLatest4<A, B, C, D, R>(
  Stream<A> a,
  Stream<B> b,
  Stream<C> c,
  Stream<D> d,
  R Function(A, B, C, D) combine,
) {
  return _combineLatest<Object?, R>(
    [a, b, c, d],
    (values) => combine(values[0] as A, values[1] as B, values[2] as C, values[3] as D),
  );
}

Stream<R> combineLatest5<A, B, C, D, E, R>(
  Stream<A> a,
  Stream<B> b,
  Stream<C> c,
  Stream<D> d,
  Stream<E> e,
  R Function(A, B, C, D, E) combine,
) {
  return _combineLatest<Object?, R>(
    [a, b, c, d, e],
    (values) => combine(
      values[0] as A,
      values[1] as B,
      values[2] as C,
      values[3] as D,
      values[4] as E,
    ),
  );
}
