import 'receipt_binary_transport_base.dart';
import 'receipt_binary_transport_stub.dart'
    if (dart.library.io) 'receipt_binary_transport_io.dart'
    as impl;

export 'receipt_binary_transport_base.dart';

ReceiptBinaryTransport createDefaultReceiptBinaryTransport() =>
    impl.createDefaultReceiptBinaryTransport();
