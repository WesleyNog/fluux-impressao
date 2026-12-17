/// A versão do agente. Vem da tag do build (`--dart-define=FLUUX_VERSAO=0.2.0`, ver o workflow): um lugar só, senão
/// o agente se acharia desatualizado para sempre. Sem a tag (build local), `-dev`, que nunca se atualiza sozinho.
/// Vai no sinal de vida (o servidor aceita `^[0-9A-Za-z.+-]{1,40}$`) e no User-Agent.
const versaoDoAgente = String.fromEnvironment('FLUUX_VERSAO', defaultValue: '0.1.0-dev');
