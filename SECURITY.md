# Segurança do Spendle

## Como avisar sobre uma falha

Achou uma falha de segurança no Spendle (no app, no site, nas funções ou nas
regras do banco)? **Não abra uma issue pública.** Avise em particular por um
destes caminhos:

- **GitHub:** aba **Security › Report a vulnerability** deste repositório.
- **E-mail:** spendle.suporte@gmail.com

Conte o que encontrou, os passos para repetir e o que alguém conseguiria
fazer com isso. A resposta chega em até 7 dias. Quando a correção sair, você
recebe o crédito no aviso, se quiser.

Por favor, teste só com contas suas. Não tente ler, alterar ou apagar dados de
outras pessoas, e não sobrecarregue o servidor.

## Versões cobertas

Só a versão mais nova (o app se atualiza sozinho no Android, e o site é
sempre o mais novo).

## O que o projeto já faz

- **Banco de dados:** todas as tabelas têm regras por usuário (RLS). Cada
  pessoa lê só as próprias linhas e as das casas e metas em que está.
- **Nenhum segredo no código:** a URL e a chave pública (anon) do Supabase
  entram na compilação pelos segredos do GitHub Actions. A chave de serviço
  (`service_role`) nunca é usada pelo app.
- **Publicação:** as ações dos workflows ficam presas a um commit, o token do
  GitHub não fica salvo nos passos seguintes, e os pacotes do app são
  conferidos pelo hash do `pubspec.lock`.
- **Atualizações do Android:** o APK é assinado pela mesma chave sempre (o
  Android recusa instalar por cima uma versão assinada por outra chave), só é
  baixado do GitHub por https, e o app confere a impressão digital (SHA-256)
  publicada no `version.json` antes de instalar.
- **Backup do Android desligado:** a sessão da conta e os dados guardados no
  celular não vão para backups nem para outro aparelho. Num celular novo, é
  só entrar de novo: os dados voltam do servidor (as compras lidas das
  notificações e o que estava esperando internet ficam no aparelho antigo).
