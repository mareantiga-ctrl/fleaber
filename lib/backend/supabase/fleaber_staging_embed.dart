/// Conditional: web → stub (empty anon); IO → local staging anon for debug.
library;

export 'fleaber_staging_embed_stub.dart'
    if (dart.library.io) 'fleaber_staging_embed_io.dart';
