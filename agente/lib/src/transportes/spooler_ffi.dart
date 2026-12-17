// ignore_for_file: camel_case_types, non_constant_identifier_names, constant_identifier_names
//
// As funções do spooler do Windows (winspool.drv), escritas à mão pelo dart:ffi, no molde do FluuxPrint.cs do Fluux
// Labels: são dez funções, e assim cada uma fica à vista (o pacote win32 6 mudou a API inteira). Todas são "leaf"
// (não chamam de volta o Dart), o que deixa o GetLastError logo depois confiável.

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

final class DOC_INFO_1 extends Struct {
  external Pointer<Utf16> pDocName;
  external Pointer<Utf16> pOutputFile;
  external Pointer<Utf16> pDatatype;
}

final class SYSTEMTIME extends Struct {
  @Uint16()
  external int wYear;
  @Uint16()
  external int wMonth;
  @Uint16()
  external int wDayOfWeek;
  @Uint16()
  external int wDay;
  @Uint16()
  external int wHour;
  @Uint16()
  external int wMinute;
  @Uint16()
  external int wSecond;
  @Uint16()
  external int wMilliseconds;
}

final class JOB_INFO_1 extends Struct {
  @Uint32()
  external int JobId;
  external Pointer<Utf16> pPrinterName;
  external Pointer<Utf16> pMachineName;
  external Pointer<Utf16> pUserName;
  external Pointer<Utf16> pDocument;
  external Pointer<Utf16> pDatatype;
  external Pointer<Utf16> pStatus;
  @Uint32()
  external int Status;
  @Uint32()
  external int Priority;
  @Uint32()
  external int Position;
  @Uint32()
  external int TotalPages;
  @Uint32()
  external int PagesPrinted;
  external SYSTEMTIME Submitted;
}

const ERROR_ACCESS_DENIED = 5;
const ERROR_INVALID_PARAMETER = 87;
const ERROR_INSUFFICIENT_BUFFER = 122;
const ERROR_INVALID_PRINTER_NAME = 1801;
const RPC_S_SERVER_UNAVAILABLE = 1722;

const JOB_CONTROL_DELETE = 5;

const JOB_STATUS_PAUSED = 0x1;
const JOB_STATUS_ERROR = 0x2;
const JOB_STATUS_DELETING = 0x4;
const JOB_STATUS_SPOOLING = 0x8;
const JOB_STATUS_PRINTING = 0x10;
const JOB_STATUS_OFFLINE = 0x20;
const JOB_STATUS_PAPEROUT = 0x40;
const JOB_STATUS_PRINTED = 0x80;
const JOB_STATUS_BLOCKED_DEVQ = 0x200;
const JOB_STATUS_USER_INTERVENTION = 0x400;
const JOB_STATUS_COMPLETE = 0x1000;

typedef _Bool1 = Int32 Function(Pointer<Void>);
typedef _Bool1D = int Function(Pointer<Void>);

class Winspool {
  Winspool._(DynamicLibrary w, DynamicLibrary k)
      : OpenPrinter = w.lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<Pointer<Void>>, Pointer<Void>),
            int Function(Pointer<Utf16>, Pointer<Pointer<Void>>, Pointer<Void>)>('OpenPrinterW', isLeaf: true),
        StartDocPrinter = w.lookupFunction<Uint32 Function(Pointer<Void>, Uint32, Pointer<DOC_INFO_1>),
            int Function(Pointer<Void>, int, Pointer<DOC_INFO_1>)>('StartDocPrinterW', isLeaf: true),
        StartPagePrinter = w.lookupFunction<_Bool1, _Bool1D>('StartPagePrinter', isLeaf: true),
        WritePrinter = w.lookupFunction<Int32 Function(Pointer<Void>, Pointer<Uint8>, Uint32, Pointer<Uint32>),
            int Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Uint32>)>('WritePrinter', isLeaf: true),
        EndPagePrinter = w.lookupFunction<_Bool1, _Bool1D>('EndPagePrinter', isLeaf: true),
        EndDocPrinter = w.lookupFunction<_Bool1, _Bool1D>('EndDocPrinter', isLeaf: true),
        AbortPrinter = w.lookupFunction<_Bool1, _Bool1D>('AbortPrinter', isLeaf: true),
        ClosePrinter = w.lookupFunction<_Bool1, _Bool1D>('ClosePrinter', isLeaf: true),
        GetJob = w.lookupFunction<Int32 Function(Pointer<Void>, Uint32, Uint32, Pointer<Uint8>, Uint32, Pointer<Uint32>),
            int Function(Pointer<Void>, int, int, Pointer<Uint8>, int, Pointer<Uint32>)>('GetJobW', isLeaf: true),
        SetJob = w.lookupFunction<Int32 Function(Pointer<Void>, Uint32, Uint32, Pointer<Uint8>, Uint32),
            int Function(Pointer<Void>, int, int, Pointer<Uint8>, int)>('SetJobW', isLeaf: true),
        GetLastError = k.lookupFunction<Uint32 Function(), int Function()>('GetLastError', isLeaf: true);

  factory Winspool.abrir() => Winspool._(DynamicLibrary.open('winspool.drv'), DynamicLibrary.open('kernel32.dll'));

  final int Function(Pointer<Utf16>, Pointer<Pointer<Void>>, Pointer<Void>) OpenPrinter;
  final int Function(Pointer<Void>, int, Pointer<DOC_INFO_1>) StartDocPrinter;
  final int Function(Pointer<Void>) StartPagePrinter;
  final int Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Uint32>) WritePrinter;
  final int Function(Pointer<Void>) EndPagePrinter;
  final int Function(Pointer<Void>) EndDocPrinter;
  final int Function(Pointer<Void>) AbortPrinter;
  final int Function(Pointer<Void>) ClosePrinter;
  final int Function(Pointer<Void>, int, int, Pointer<Uint8>, int, Pointer<Uint32>) GetJob;
  final int Function(Pointer<Void>, int, int, Pointer<Uint8>, int) SetJob;
  final int Function() GetLastError;
}

/// O código do Windows em português, para o log e o painel da casa.
String erroDoWindows(String onde, int codigo, {String? fila}) {
  final frase = switch (codigo) {
    ERROR_INVALID_PRINTER_NAME =>
      'a impressora "${fila ?? ''}" não existe neste Windows: confira o nome em Configurações › Impressoras e scanners',
    ERROR_ACCESS_DENIED => 'o Windows negou acesso à impressora',
    RPC_S_SERVER_UNAVAILABLE => 'o serviço de impressão do Windows (Spooler) está parado',
    _ => 'erro do Windows $codigo',
  };
  return '$onde: $frase';
}

String descreverTrabalho(int st) {
  final partes = <String>[
    if (st & JOB_STATUS_PAUSED != 0) 'pausado',
    if (st & JOB_STATUS_ERROR != 0) 'erro',
    if (st & JOB_STATUS_DELETING != 0) 'apagando',
    if (st & JOB_STATUS_SPOOLING != 0) 'gravando',
    if (st & JOB_STATUS_PRINTING != 0) 'imprimindo',
    if (st & JOB_STATUS_OFFLINE != 0) 'impressora offline',
    if (st & JOB_STATUS_PAPEROUT != 0) 'sem papel',
    if (st & JOB_STATUS_BLOCKED_DEVQ != 0) 'bloqueado',
    if (st & JOB_STATUS_USER_INTERVENTION != 0) 'precisa de alguém na impressora',
  ];
  return partes.isEmpty ? 'aguardando' : partes.join(', ');
}

/// O resultado da impressão crua, que volta do isolate: só tipos simples.
typedef SaidaDoSpooler = ({bool ok, String? erro, int ms});

/// Imprime os bytes crus na fila do Windows e espera o trabalho SAIR dela (o FluuxPrint.cs, passo a passo):
///
/// - `RAW` no StartDocPrinter: o driver não reinterpreta os bytes;
/// - qualquer falha antes do EndDocPrinter ABORTA o trabalho (nunca um cupom pela metade);
/// - o "ok" só quando o trabalho deixou a fila (ou ficou como impresso, com "manter documentos impressos");
/// - não saiu no prazo: CANCELA, para não sair sozinho mais tarde, quando o Fluux já tiver mandado outro.
///
/// Bloqueia: roda dentro de um isolate (`Isolate.run`), para não parar o sinal de vida.
SaidaDoSpooler imprimirNoSpooler(String fila, Uint8List bytes, {required String documento, int esperaMs = 15000}) {
  final relogio = Stopwatch()..start();
  final ws = Winspool.abrir();
  final nomeDaFila = fila.toNativeUtf16();
  final ph = calloc<Pointer<Void>>();
  try {
    if (ws.OpenPrinter(nomeDaFila, ph, nullptr) == 0) {
      return (ok: false, erro: erroDoWindows('OpenPrinter', ws.GetLastError(), fila: fila), ms: relogio.elapsedMilliseconds);
    }
    final h = ph.value;
    final di = calloc<DOC_INFO_1>();
    final nomeDoDoc = documento.toNativeUtf16();
    final raw = 'RAW'.toNativeUtf16();
    final buffer = calloc<Uint8>(bytes.length);
    final escritos = calloc<Uint32>();
    var aberto = false;
    try {
      di.ref
        ..pDocName = nomeDoDoc
        ..pOutputFile = nullptr
        ..pDatatype = raw;
      final jobId = ws.StartDocPrinter(h, 1, di);
      if (jobId == 0) {
        return (ok: false, erro: erroDoWindows('StartDocPrinter', ws.GetLastError()), ms: relogio.elapsedMilliseconds);
      }
      aberto = true;
      if (ws.StartPagePrinter(h) == 0) {
        return (ok: false, erro: erroDoWindows('StartPagePrinter', ws.GetLastError()), ms: relogio.elapsedMilliseconds);
      }
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      if (ws.WritePrinter(h, buffer, bytes.length, escritos) == 0) {
        return (ok: false, erro: erroDoWindows('WritePrinter', ws.GetLastError()), ms: relogio.elapsedMilliseconds);
      }
      if (escritos.value != bytes.length) {
        return (ok: false, erro: 'escrita parcial: ${escritos.value} de ${bytes.length} bytes', ms: relogio.elapsedMilliseconds);
      }
      if (ws.EndPagePrinter(h) == 0) {
        return (ok: false, erro: erroDoWindows('EndPagePrinter', ws.GetLastError()), ms: relogio.elapsedMilliseconds);
      }
      // Só aqui o trabalho vai ao spooler. Se falhar, nada saiu.
      if (ws.EndDocPrinter(h) == 0) {
        return (ok: false, erro: erroDoWindows('EndDocPrinter', ws.GetLastError()), ms: relogio.elapsedMilliseconds);
      }
      aberto = false;

      // Esperar o trabalho sair da fila.
      final espera = Stopwatch()..start();
      var ultimo = 0;
      String? erroDaConsulta;
      while (espera.elapsedMilliseconds < esperaMs) {
        final st = _estadoDoTrabalho(ws, h, jobId);
        if (st.saiu) return (ok: true, erro: null, ms: relogio.elapsedMilliseconds);
        if (st.estado != null) {
          ultimo = st.estado!;
          if (ultimo & (JOB_STATUS_PRINTED | JOB_STATUS_COMPLETE) != 0) {
            return (ok: true, erro: null, ms: relogio.elapsedMilliseconds);
          }
        } else {
          erroDaConsulta = st.erro;
        }
        sleep(const Duration(milliseconds: 200));
      }

      final cancelou = ws.SetJob(h, jobId, 0, nullptr, JOB_CONTROL_DELETE) != 0;
      final codigoDoCancelamento = cancelou ? 0 : ws.GetLastError();
      final motivo = StringBuffer(
          'a impressora não recebeu o cupom em ${esperaMs ~/ 1000} s (estado: ${descreverTrabalho(ultimo)})');
      if (erroDaConsulta != null) motivo.write('; $erroDaConsulta');
      motivo.write(cancelou
          ? '; cancelado para não sair depois'
          : '; ATENÇÃO: não consegui cancelar ($codigoDoCancelamento), ele pode sair quando a impressora voltar');
      return (ok: false, erro: motivo.toString(), ms: relogio.elapsedMilliseconds);
    } finally {
      // Qualquer saída antes do EndDocPrinter: aborta. O EndDocPrinter aqui comitaria um cupom pela metade.
      if (aberto) ws.AbortPrinter(h);
      ws.ClosePrinter(h);
      calloc.free(escritos);
      calloc.free(buffer);
      calloc.free(raw);
      calloc.free(nomeDoDoc);
      calloc.free(di);
    }
  } finally {
    calloc.free(ph);
    calloc.free(nomeDaFila);
  }
}

/// `saiu`: o trabalho não existe mais na fila (o spooler entregou os bytes à porta). `estado`: os bits dele. Nenhum
/// dos dois: a consulta falhou, com o motivo.
({bool saiu, int? estado, String? erro}) _estadoDoTrabalho(Winspool ws, Pointer<Void> h, int jobId) {
  final necessario = calloc<Uint32>();
  try {
    if (ws.GetJob(h, jobId, 1, nullptr, 0, necessario) == 0) {
      final codigo = ws.GetLastError();
      if (codigo == ERROR_INVALID_PARAMETER) return (saiu: true, estado: null, erro: null);
      if (codigo != ERROR_INSUFFICIENT_BUFFER || necessario.value == 0) {
        return (saiu: false, estado: null, erro: erroDoWindows('GetJob', codigo));
      }
    }
    final tamanho = necessario.value;
    if (tamanho == 0) return (saiu: false, estado: null, erro: 'GetJob: o Windows não disse o tamanho');
    final buf = calloc<Uint8>(tamanho);
    try {
      if (ws.GetJob(h, jobId, 1, buf, tamanho, necessario) == 0) {
        final codigo = ws.GetLastError();
        if (codigo == ERROR_INVALID_PARAMETER) return (saiu: true, estado: null, erro: null);
        return (saiu: false, estado: null, erro: erroDoWindows('GetJob', codigo));
      }
      return (saiu: false, estado: buf.cast<JOB_INFO_1>().ref.Status, erro: null);
    } finally {
      calloc.free(buf);
    }
  } finally {
    calloc.free(necessario);
  }
}
