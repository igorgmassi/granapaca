import 'dart:typed_data';

const int _gzipId1 = 0x1F;
const int _gzipId2 = 0x8B;
const int _gzipMethodDeflate = 0x08;
const int _gzipFlagFhcrc = 0x02;
const int _gzipFlagFextra = 0x04;
const int _gzipFlagFname = 0x08;
const int _gzipFlagFcomment = 0x10;
const int _gzipFlagReservedMask = 0xE0;
const int _gzipOsUnknown = 0xFF;

const int _maxHuffmanBits = 15;
const int _windowSize = 32768;
const int _minMatchLength = 3;
const int _maxMatchLength = 258;
const int _maxStoredBlockSize = 65535;
const int _hashBits = 15;
const int _hashSize = 1 << _hashBits;
const int _hashMask = _hashSize - 1;

const List<int> _lengthBase = [
  3, 4, 5, 6, 7, 8, 9, 10,
  11, 13, 15, 17, 19, 23, 27, 31,
  35, 43, 51, 59, 67, 83, 99, 115,
  131, 163, 195, 227, 258,
];

const List<int> _lengthExtraBits = [
  0, 0, 0, 0, 0, 0, 0, 0,
  1, 1, 1, 1, 2, 2, 2, 2,
  3, 3, 3, 3, 4, 4, 4, 4,
  5, 5, 5, 5, 0,
];

const List<int> _distanceBase = [
  1, 2, 3, 4, 5, 7, 9, 13,
  17, 25, 33, 49, 65, 97, 129, 193,
  257, 385, 513, 769, 1025, 1537, 2049, 3073,
  4097, 6145, 8193, 12289, 16385, 24577,
];

const List<int> _distanceExtraBits = [
  0, 0, 0, 0, 1, 1, 2, 2,
  3, 3, 4, 4, 5, 5, 6, 6,
  7, 7, 8, 8, 9, 9, 10, 10,
  11, 11, 12, 12, 13, 13,
];

const List<int> _codeLengthOrder = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
];

final Uint32List _crcTable = _buildCrc32Table();
final _HuffmanTable _fixedLitLenTable = _HuffmanTable.fromLengths(
  _fixedLitLenLengths(),
);
final _HuffmanTable _fixedDistTable = _HuffmanTable.fromLengths(
  List<int>.filled(32, 5),
);

Uint32List _buildCrc32Table() {
  final table = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    var value = i;
    for (var bit = 0; bit < 8; bit++) {
      if ((value & 1) != 0) {
        value = ((value >>> 1) ^ 0xEDB88320) >>> 0;
      } else {
        value = value >>> 1;
      }
    }
    table[i] = value >>> 0;
  }
  return table;
}

int _crc32(Uint8List data, int start, int end) {
  var crc = 0xFFFFFFFF;
  for (var i = start; i < end; i++) {
    crc = (_crcTable[(crc ^ data[i]) & 0xFF] ^ (crc >>> 8)) >>> 0;
  }
  return (crc ^ 0xFFFFFFFF) >>> 0;
}

List<int> _fixedLitLenLengths() {
  final lengths = List<int>.filled(288, 0);
  for (var i = 0; i <= 143; i++) {
    lengths[i] = 8;
  }
  for (var i = 144; i <= 255; i++) {
    lengths[i] = 9;
  }
  for (var i = 256; i <= 279; i++) {
    lengths[i] = 7;
  }
  for (var i = 280; i <= 287; i++) {
    lengths[i] = 8;
  }
  return lengths;
}

int _reverseBits(int code, int length) {
  var value = code;
  var reversed = 0;
  for (var i = 0; i < length; i++) {
    reversed = (reversed << 1) | (value & 1);
    value >>>= 1;
  }
  return reversed;
}

int _hash3(Uint8List data, int pos) {
  final key = ((data[pos] << 16) | (data[pos + 1] << 8) | data[pos + 2]) >>> 0;
  final low = (key * 0x79B1) & 0xFFFFFFFF;
  final high = ((key * 0x9E37) & 0xFFFF) << 16;
  return (((low + high) >>> 0) >>> (32 - _hashBits)) & _hashMask;
}

/// Pure-Dart RFC 1952 gzip encoder producing streams accepted by `dart:io`,
/// `zlib`, and browser `DecompressionStream('gzip')`.
Uint8List gpacaPureGzipEncode(Uint8List input) {
  final deflated = _deflateFixedOrStored(input);
  final crc = _crc32(input, 0, input.length);
  final isize = input.length & 0xFFFFFFFF;
  final out = Uint8List(10 + deflated.length + 8);
  out[0] = _gzipId1;
  out[1] = _gzipId2;
  out[2] = _gzipMethodDeflate;
  out[3] = 0;
  out[4] = 0;
  out[5] = 0;
  out[6] = 0;
  out[7] = 0;
  out[8] = 0;
  out[9] = _gzipOsUnknown;
  out.setRange(10, 10 + deflated.length, deflated);
  final trailer = 10 + deflated.length;
  out[trailer] = crc & 0xFF;
  out[trailer + 1] = (crc >>> 8) & 0xFF;
  out[trailer + 2] = (crc >>> 16) & 0xFF;
  out[trailer + 3] = (crc >>> 24) & 0xFF;
  out[trailer + 4] = isize & 0xFF;
  out[trailer + 5] = (isize >>> 8) & 0xFF;
  out[trailer + 6] = (isize >>> 16) & 0xFF;
  out[trailer + 7] = (isize >>> 24) & 0xFF;
  return out;
}

Uint8List _deflateFixedOrStored(Uint8List input) {
  if (input.isEmpty) {
    return Uint8List.fromList(const [0x03, 0x00]);
  }
  final fixed = _deflateFixedHuffman(input);
  final storedSize =
      input.length +
      ((input.length + _maxStoredBlockSize - 1) ~/ _maxStoredBlockSize) * 5;
  if (fixed.length <= storedSize) {
    return fixed;
  }
  return _deflateStored(input);
}

Uint8List _deflateStored(Uint8List input) {
  final builder = BytesBuilder(copy: false);
  var offset = 0;
  while (offset < input.length) {
    final remaining = input.length - offset;
    final chunkLen = remaining > _maxStoredBlockSize
        ? _maxStoredBlockSize
        : remaining;
    final isFinal = (offset + chunkLen) == input.length;
    final nlen = (~chunkLen) & 0xFFFF;
    builder.addByte(isFinal ? 0x01 : 0x00);
    builder.addByte(chunkLen & 0xFF);
    builder.addByte((chunkLen >>> 8) & 0xFF);
    builder.addByte(nlen & 0xFF);
    builder.addByte((nlen >>> 8) & 0xFF);
    builder.add(Uint8List.sublistView(input, offset, offset + chunkLen));
    offset += chunkLen;
  }
  return builder.takeBytes();
}

Uint8List _deflateFixedHuffman(Uint8List input) {
  final writer = _BitWriter();
  writer.writeBits(1, 1);
  writer.writeBits(1, 2);

  final head = Int32List(_hashSize)..fillRange(0, _hashSize, -1);
  final prev = Int32List(input.length)..fillRange(0, input.length, -1);
  final length = input.length;
  var pos = 0;

  while (pos < length) {
    var bestLen = 0;
    var bestDist = 0;
    if (pos + _minMatchLength <= length) {
      final hash = _hash3(input, pos);
      var candidate = head[hash];
      prev[pos] = candidate;
      head[hash] = pos;

      var steps = 0;
      final minPos = pos > _windowSize ? pos - _windowSize : 0;
      while (candidate >= minPos && steps < 32) {
        final maxLen = (length - pos) < _maxMatchLength
            ? (length - pos)
            : _maxMatchLength;
        var matchLen = 0;
        while (matchLen < maxLen &&
            input[candidate + matchLen] == input[pos + matchLen]) {
          matchLen++;
        }
        if (matchLen >= _minMatchLength && matchLen > bestLen) {
          bestLen = matchLen;
          bestDist = pos - candidate;
          if (bestLen == maxLen) break;
        }
        candidate = prev[candidate];
        steps++;
      }
    }

    if (bestLen >= _minMatchLength) {
      _writeFixedLength(writer, bestLen);
      _writeFixedDistance(writer, bestDist);
      final end = pos + bestLen;
      for (var i = pos + 1; i < end && i + _minMatchLength <= length; i++) {
        final hash = _hash3(input, i);
        prev[i] = head[hash];
        head[hash] = i;
      }
      pos = end;
    } else {
      _writeFixedLiteral(writer, input[pos]);
      pos++;
    }
  }

  _writeFixedLiteral(writer, 256);
  return writer.finish();
}

void _writeFixedLiteral(_BitWriter writer, int symbol) {
  if (symbol <= 143) {
    writer.writeBits(_reverseBits(0x30 + symbol, 8), 8);
  } else if (symbol <= 255) {
    writer.writeBits(_reverseBits(0x190 + (symbol - 144), 9), 9);
  } else if (symbol <= 279) {
    writer.writeBits(_reverseBits(symbol - 256, 7), 7);
  } else {
    writer.writeBits(_reverseBits(0xC0 + (symbol - 280), 8), 8);
  }
}

void _writeFixedLength(_BitWriter writer, int matchLength) {
  for (var i = _lengthBase.length - 1; i >= 0; i--) {
    if (matchLength >= _lengthBase[i]) {
      _writeFixedLiteral(writer, 257 + i);
      final extraBits = _lengthExtraBits[i];
      if (extraBits > 0) {
        writer.writeBits(matchLength - _lengthBase[i], extraBits);
      }
      return;
    }
  }
  throw StateError('Invalid DEFLATE match length: $matchLength');
}

void _writeFixedDistance(_BitWriter writer, int distance) {
  for (var i = _distanceBase.length - 1; i >= 0; i--) {
    if (distance >= _distanceBase[i]) {
      writer.writeBits(_reverseBits(i, 5), 5);
      final extraBits = _distanceExtraBits[i];
      if (extraBits > 0) {
        writer.writeBits(distance - _distanceBase[i], extraBits);
      }
      return;
    }
  }
  throw StateError('Invalid DEFLATE match distance: $distance');
}

/// Pure-Dart RFC 1952 gzip decoder supporting concatenated members, optional
/// headers (`FEXTRA`, `FNAME`, `FCOMMENT`, `FHCRC`), all DEFLATE block types
/// (stored, fixed Huffman, dynamic Huffman), CRC-32/ISIZE validation, and
/// strict [maxOutputBytes] enforcement against decompression bombs.
Uint8List gpacaPureGzipDecode(
  Uint8List input, {
  int maxOutputBytes = 32 * 1024 * 1024,
}) {
  if (maxOutputBytes <= 0) {
    throw ArgumentError.value(
      maxOutputBytes,
      'maxOutputBytes',
      'Maximum uncompressed size must be positive.',
    );
  }
  if (input.length < 20 ||
      input[0] != _gzipId1 ||
      input[1] != _gzipId2 ||
      input[2] != _gzipMethodDeflate ||
      (input[3] & _gzipFlagReservedMask) != 0) {
    throw const FormatException(
      'Não foi possível descomprimir o conteúdo do arquivo .gpaca.',
    );
  }

  final estimatedCapacity = input.length * 4;
  final cappedInitial = estimatedCapacity > (256 * 1024)
      ? 256 * 1024
      : estimatedCapacity;
  final initialCapacity = cappedInitial < 256
      ? (maxOutputBytes < 256 ? maxOutputBytes : 256)
      : (cappedInitial > maxOutputBytes ? maxOutputBytes : cappedInitial);
  final output = _BoundedOutputBuffer(
    maxBytes: maxOutputBytes,
    initialCapacity: initialCapacity,
  );
  final reader = _BitReader(input);
  try {
    while (reader.byteOffset < input.length) {
      _decodeGzipMember(input, reader, output);
    }
    return output.takeBytes();
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException(
      'Não foi possível descomprimir o conteúdo do arquivo .gpaca.',
    );
  } finally {
    output.zeroize();
  }
}

void _decodeGzipMember(
  Uint8List input,
  _BitReader reader,
  _BoundedOutputBuffer output,
) {
  final memberStart = reader.byteOffset;
  if (input.length - memberStart < 20) {
    throw const FormatException(
      'Não foi possível descomprimir o conteúdo do arquivo .gpaca.',
    );
  }
  final id1 = reader.readByte();
  final id2 = reader.readByte();
  final cm = reader.readByte();
  final flg = reader.readByte();
  reader.skipBytes(6);

  if (id1 != _gzipId1 ||
      id2 != _gzipId2 ||
      cm != _gzipMethodDeflate ||
      (flg & _gzipFlagReservedMask) != 0) {
    throw const FormatException(
      'Não foi possível descomprimir o conteúdo do arquivo .gpaca.',
    );
  }

  if ((flg & _gzipFlagFextra) != 0) {
    final xlen = reader.readUint16Le();
    reader.skipBytes(xlen);
  }
  if ((flg & _gzipFlagFname) != 0) {
    reader.skipNullTerminatedString();
  }
  if ((flg & _gzipFlagFcomment) != 0) {
    reader.skipNullTerminatedString();
  }
  if ((flg & _gzipFlagFhcrc) != 0) {
    final headerEnd = reader.byteOffset;
    final expectedHcrc = reader.readUint16Le();
    final actualHcrc = _crc32(input, memberStart, headerEnd) & 0xFFFF;
    if (expectedHcrc != actualHcrc) {
      throw const FormatException(
        'Cabeçalho gzip do arquivo .gpaca corrompido.',
      );
    }
  }

  final outStart = output.length;
  var isFinal = false;
  while (!isFinal) {
    isFinal = reader.readBits(1) == 1;
    final blockType = reader.readBits(2);
    switch (blockType) {
      case 0:
        _decodeStoredBlock(reader, output);
      case 1:
        _decodeHuffmanBlock(reader, output, outStart, _fixedLitLenTable, _fixedDistTable);
      case 2:
        final tables = _readDynamicHuffmanTables(reader);
        _decodeHuffmanBlock(reader, output, outStart, tables.$1, tables.$2);
      default:
        throw const FormatException(
          'Bloco DEFLATE inválido no arquivo .gpaca.',
        );
    }
  }

  reader.alignToByte();
  final expectedCrc = reader.readUint32Le();
  final expectedSize = reader.readUint32Le();
  final actualSize = (output.length - outStart) & 0xFFFFFFFF;
  if (actualSize != expectedSize) {
    throw const FormatException(
      'Integridade do arquivo .gpaca compactado inválida.',
    );
  }
  final actualCrc = _crc32(output.buffer, outStart, output.length);
  if (actualCrc != expectedCrc) {
    throw const FormatException(
      'Verificação CRC-32 do arquivo .gpaca compactado falhou.',
    );
  }
}

void _decodeStoredBlock(_BitReader reader, _BoundedOutputBuffer output) {
  reader.alignToByte();
  final len = reader.readUint16Le();
  final nlen = reader.readUint16Le();
  if (((len ^ nlen) & 0xFFFF) != 0xFFFF) {
    throw const FormatException(
      'Bloco gzip sem compressão inválido no arquivo .gpaca.',
    );
  }
  final bytes = reader.readBytesSlice(len);
  output.addBytes(bytes);
}

(_HuffmanTable, _HuffmanTable) _readDynamicHuffmanTables(_BitReader reader) {
  final hlit = reader.readBits(5) + 257;
  final hdist = reader.readBits(5) + 1;
  final hclen = reader.readBits(4) + 4;
  if (hlit > 286 || hdist > 30) {
    throw const FormatException(
      'Tabela Huffman inválida no arquivo .gpaca.',
    );
  }

  final codeLenLengths = List<int>.filled(19, 0);
  for (var i = 0; i < hclen; i++) {
    codeLenLengths[_codeLengthOrder[i]] = reader.readBits(3);
  }
  final codeLenTable = _HuffmanTable.fromLengths(codeLenLengths);

  final total = hlit + hdist;
  final allLengths = List<int>.filled(total, 0);
  var index = 0;
  while (index < total) {
    final symbol = codeLenTable.decode(reader);
    if (symbol < 16) {
      allLengths[index++] = symbol;
    } else if (symbol == 16) {
      if (index == 0) {
        throw const FormatException(
          'Sequência Huffman inválida no arquivo .gpaca.',
        );
      }
      final repeat = reader.readBits(2) + 3;
      final value = allLengths[index - 1];
      if (index + repeat > total) {
        throw const FormatException(
          'Sequência Huffman fora do limite no arquivo .gpaca.',
        );
      }
      for (var i = 0; i < repeat; i++) {
        allLengths[index++] = value;
      }
    } else if (symbol == 17) {
      final repeat = reader.readBits(3) + 3;
      if (index + repeat > total) {
        throw const FormatException(
          'Sequência Huffman fora do limite no arquivo .gpaca.',
        );
      }
      index += repeat;
    } else if (symbol == 18) {
      final repeat = reader.readBits(7) + 11;
      if (index + repeat > total) {
        throw const FormatException(
          'Sequência Huffman fora do limite no arquivo .gpaca.',
        );
      }
      index += repeat;
    } else {
      throw const FormatException(
        'Símbolo Huffman desconhecido no arquivo .gpaca.',
      );
    }
  }

  final litLenTable = _HuffmanTable.fromLengths(allLengths.sublist(0, hlit));
  final distTable = _HuffmanTable.fromLengths(
    allLengths.sublist(hlit, total),
    allowEmpty: true,
  );
  return (litLenTable, distTable);
}

void _decodeHuffmanBlock(
  _BitReader reader,
  _BoundedOutputBuffer output,
  int memberOutStart,
  _HuffmanTable litLenTable,
  _HuffmanTable distTable,
) {
  while (true) {
    final symbol = litLenTable.decode(reader);
    if (symbol < 256) {
      output.addByte(symbol);
    } else if (symbol == 256) {
      return;
    } else {
      final lenIndex = symbol - 257;
      if (lenIndex < 0 || lenIndex >= _lengthBase.length) {
        throw const FormatException(
          'Comprimento DEFLATE inválido no arquivo .gpaca.',
        );
      }
      final matchLength =
          _lengthBase[lenIndex] + reader.readBits(_lengthExtraBits[lenIndex]);
      final distSymbol = distTable.decode(reader);
      if (distSymbol < 0 || distSymbol >= _distanceBase.length) {
        throw const FormatException(
          'Distância DEFLATE inválida no arquivo .gpaca.',
        );
      }
      final distance =
          _distanceBase[distSymbol] +
          reader.readBits(_distanceExtraBits[distSymbol]);
      output.copyFromHistory(distance, matchLength, memberOutStart);
    }
  }
}

class _BitWriter {
  final BytesBuilder _bytes = BytesBuilder(copy: false);
  int _bitBuffer = 0;
  int _bitCount = 0;

  void writeBits(int value, int count) {
    _bitBuffer |= (value & ((1 << count) - 1)) << _bitCount;
    _bitCount += count;
    while (_bitCount >= 8) {
      _bytes.addByte(_bitBuffer & 0xFF);
      _bitBuffer >>>= 8;
      _bitCount -= 8;
    }
  }

  Uint8List finish() {
    if (_bitCount > 0) {
      _bytes.addByte(_bitBuffer & 0xFF);
      _bitBuffer = 0;
      _bitCount = 0;
    }
    return _bytes.takeBytes();
  }
}

class _BitReader {
  _BitReader(this._data);

  final Uint8List _data;
  int byteOffset = 0;
  int _bitBuffer = 0;
  int _bitCount = 0;

  int readBits(int count) {
    if (count == 0) return 0;
    while (_bitCount < count) {
      if (byteOffset >= _data.length) {
        throw const FormatException(
          'Arquivo .gpaca compactado truncado ou incompleto.',
        );
      }
      _bitBuffer |= _data[byteOffset++] << _bitCount;
      _bitCount += 8;
    }
    final result = _bitBuffer & ((1 << count) - 1);
    _bitBuffer >>>= count;
    _bitCount -= count;
    return result;
  }

  void alignToByte() {
    final discard = _bitCount & 7;
    if (discard > 0) {
      _bitBuffer >>>= discard;
      _bitCount -= discard;
    }
    while (_bitCount >= 8) {
      byteOffset--;
      _bitCount -= 8;
    }
    _bitBuffer = 0;
    _bitCount = 0;
  }

  int readByte() {
    alignToByte();
    if (byteOffset >= _data.length) {
      throw const FormatException(
        'Arquivo .gpaca compactado truncado ou incompleto.',
      );
    }
    return _data[byteOffset++];
  }

  int readUint16Le() {
    final b0 = readByte();
    final b1 = readByte();
    return b0 | (b1 << 8);
  }

  int readUint32Le() {
    final b0 = readByte();
    final b1 = readByte();
    final b2 = readByte();
    final b3 = readByte();
    return (b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)) >>> 0;
  }

  void skipBytes(int count) {
    alignToByte();
    if (count < 0 || byteOffset + count > _data.length) {
      throw const FormatException(
        'Arquivo .gpaca compactado truncado ou incompleto.',
      );
    }
    byteOffset += count;
  }

  void skipNullTerminatedString() {
    alignToByte();
    while (byteOffset < _data.length) {
      if (_data[byteOffset++] == 0) {
        return;
      }
    }
    throw const FormatException(
      'Arquivo .gpaca compactado truncado ou incompleto.',
    );
  }

  Uint8List readBytesSlice(int count) {
    alignToByte();
    if (count < 0 || byteOffset + count > _data.length) {
      throw const FormatException(
        'Arquivo .gpaca compactado truncado ou incompleto.',
      );
    }
    final slice = Uint8List.sublistView(_data, byteOffset, byteOffset + count);
    byteOffset += count;
    return slice;
  }
}

class _BoundedOutputBuffer {
  _BoundedOutputBuffer({
    required this.maxBytes,
    required int initialCapacity,
  }) : _buffer = Uint8List(initialCapacity);

  final int maxBytes;
  Uint8List _buffer;
  int _length = 0;

  int get length => _length;
  Uint8List get buffer => _buffer;

  void _ensureAdditional(int additional) {
    if (additional < 0 || additional > maxBytes - _length) {
      throw const FormatException(
        'O arquivo .gpaca excede o limite seguro de tamanho descomprimido.',
      );
    }
    final needed = _length + additional;
    if (needed <= _buffer.length) return;
    var nextCap = _buffer.isEmpty ? 256 : _buffer.length;
    while (nextCap < needed) {
      nextCap = nextCap > (maxBytes ~/ 2) ? maxBytes : nextCap * 2;
    }
    final next = Uint8List(nextCap);
    next.setRange(0, _length, _buffer);
    _buffer.fillRange(0, _length, 0);
    _buffer = next;
  }

  void addByte(int value) {
    _ensureAdditional(1);
    _buffer[_length++] = value;
  }

  void addBytes(Uint8List bytes) {
    if (bytes.isEmpty) return;
    _ensureAdditional(bytes.length);
    _buffer.setRange(_length, _length + bytes.length, bytes);
    _length += bytes.length;
  }

  void copyFromHistory(int distance, int matchLength, int memberStart) {
    if (distance < 1 || distance > (_length - memberStart)) {
      throw const FormatException(
        'Referência DEFLATE fora da janela no arquivo .gpaca.',
      );
    }
    _ensureAdditional(matchLength);
    var source = _length - distance;
    for (var i = 0; i < matchLength; i++) {
      _buffer[_length++] = _buffer[source++];
    }
  }

  Uint8List takeBytes() => Uint8List.fromList(Uint8List.sublistView(_buffer, 0, _length));

  void zeroize() {
    _buffer.fillRange(0, _length, 0);
    _length = 0;
  }
}

class _HuffmanTable {
  _HuffmanTable._(this._counts, this._symbols, this._minBits, this._maxBits);

  final Int32List _counts;
  final Int32List _symbols;
  final int _minBits;
  final int _maxBits;

  factory _HuffmanTable.fromLengths(
    List<int> lengths, {
    bool allowEmpty = false,
  }) {
    final counts = Int32List(_maxHuffmanBits + 1);
    var minBits = _maxHuffmanBits + 1;
    var maxBits = 0;
    for (final len in lengths) {
      if (len < 0 || len > _maxHuffmanBits) {
        throw const FormatException(
          'Tamanho de código Huffman inválido no arquivo .gpaca.',
        );
      }
      if (len > 0) {
        counts[len]++;
        if (len < minBits) minBits = len;
        if (len > maxBits) maxBits = len;
      }
    }
    if (maxBits == 0) {
      if (allowEmpty) {
        return _HuffmanTable._(counts, Int32List(0), 0, 0);
      }
      throw const FormatException(
        'Tabela Huffman vazia no arquivo .gpaca.',
      );
    }

    var available = 1;
    for (var bits = 1; bits <= maxBits; bits++) {
      available <<= 1;
      available -= counts[bits];
      if (available < 0) {
        throw const FormatException(
          'Tabela Huffman inválida no arquivo .gpaca.',
        );
      }
    }

    final offsets = Int32List(_maxHuffmanBits + 1);
    var sum = 0;
    for (var bits = 1; bits <= maxBits; bits++) {
      offsets[bits] = sum;
      sum += counts[bits];
    }
    final symbols = Int32List(sum);
    for (var symbol = 0; symbol < lengths.length; symbol++) {
      final len = lengths[symbol];
      if (len > 0) {
        symbols[offsets[len]++] = symbol;
      }
    }
    return _HuffmanTable._(counts, symbols, minBits, maxBits);
  }

  int decode(_BitReader reader) {
    if (_maxBits == 0) {
      throw const FormatException(
        'Tabela Huffman vazia no arquivo .gpaca.',
      );
    }
    var code = 0;
    var first = 0;
    var index = 0;
    for (var len = 1; len <= _maxBits; len++) {
      code |= reader.readBits(1);
      final count = len < _minBits ? 0 : _counts[len];
      if (code - count < first) {
        return _symbols[index + (code - first)];
      }
      index += count;
      first = (first + count) << 1;
      code <<= 1;
    }
    throw const FormatException(
      'Código Huffman inválido no arquivo .gpaca.',
    );
  }
}
