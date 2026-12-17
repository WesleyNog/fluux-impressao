import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// O nome do mutex que diz "o agente está aberto". O instalador (o [Code] do FluuxImpressao.iss) espera ele sumir
/// antes de trocar os arquivos: o agente termina o cupom em curso e confirma no Fluux antes de fechar. Mudou aqui,
/// muda lá.
const nomeDoSinalDoAgente = 'FluuxImpressaoAgente';

int? _sinal;

/// Segura o mutex até o processo sair (o Windows o solta sozinho). Fora do Windows não faz nada.
void segurarSinalDoAgente() {
  if (!Platform.isWindows || _sinal != null) return;
  try {
    final criar = DynamicLibrary.open('kernel32.dll').lookupFunction<
        IntPtr Function(Pointer<Void>, Int32, Pointer<Utf16>),
        int Function(Pointer<Void>, int, Pointer<Utf16>)>('CreateMutexW');
    final nome = nomeDoSinalDoAgente.toNativeUtf16();
    _sinal = criar(nullptr, 0, nome);
    malloc.free(nome);
  } catch (_) {
    // Sem o sinal, o instalador não espera e fecha o agente à força (CloseApplications): continua funcionando.
  }
}
