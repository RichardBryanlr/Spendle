# Spendle

Controle financeiro pessoal com os dados **sincronizados em tempo real**: o que
você muda no celular aparece no computador e na web na hora, e vice-versa.

Publicado hoje para **Android** (APK), **Windows** (zip) e **Web** (GitHub Pages).
O código também compila para iOS, macOS e Linux, mas essas versões não são
publicadas.

- **Flutter** (um único código para todas as plataformas)
- **Supabase** (Postgres + login + Realtime)
- **Riverpod** (estado)

## Design

Fonte **Comfortaa**, cartões de vidro fosco e **12 temas** (claros e escuros;
o padrão é *Musgo e lima*). No celular o app ocupa a tela inteira, com abas
embaixo e painéis que sobem do rodapé; no Windows abre numa janela estreita,
sem moldura, e na web aparece centralizado.

## Funcionalidades

| Onde | O que faz |
|------|-----------|
| **Tela inicial** | Salário (só o salário; férias e 13º aparecem numa linha embaixo dele no mês em que caem e entram no Saldo), receita extra do mês, Reserva Livre, abas *Despesas mensais* / *Gastos avulsos*, Fatura com bolinha de status (toque nela para ver o que cada cor quer dizer) e Saldo. Arraste para os lados para trocar de mês. Na primeira abertura o app pergunta o seu nome, o salário bruto e o líquido (Ajustes > Sobre você); o bruto já preenche as férias e o 13º (migração 0026). |
| **Despesas** | Parcelas (`2/10`), marcar como pago, renomear tocando no nome, excluir várias segurando a linha (celular) ou pela lixeira (computador). |
| **Cartões** | Carrossel de cartões com banco, cor e dia de fechamento; a fatura e a lista filtram pelo cartão escolhido. |
| **Perfis** | Botão redondo no canto superior esquerdo: *Pessoal*, cada **empresa** e cada **casa compartilhada**. |
| **Empresas** | Receita, despesas, avulsos, cartões e lista de compras separados das finanças pessoais (Ajustes › Empresas). |
| **Casas compartilhadas** | Despesas da casa vistas por todos os membros, com código de convite e divisão igual, proporcional à renda ou por sobra. Quem sai escolhe o destino de cada conta que ainda rola (só para si, cópia para os dois ou fica na casa), e ninguém apaga nem leva embora a conta lançada por outra pessoa (migração 0019). Cada pessoa escolhe o próprio nome em Ajustes > Sobre você, e pode dar apelidos a quem divide casas e metas com ela, que só ela vê (migração 0022). |
| **Vales** | Vale-refeição e vale-alimentação, gastos por data e o que passa do vale entra na fatura. Cada vale marca para que tipos de gasto serve (mercado e gasolina, por exemplo), e o gasto novo já escolhe o vale certo. Cada vale vira um cartão 3D com as cores que você escolher, mostrando quanto sobra no mês (migração 0025). Lê a nota fiscal e o código de barras pela câmera. |
| **Lista de compras** | Um ou mais **mercados** por perfil, cada um num cartão 3D com duas cores (as redes conhecidas já vêm com as cores delas; migração 0027), preço sugerido por mercado, leitor de código de barras (nome do produto pelas bases abertas Open Food, Beauty, Products e Pet Food Facts; o nome digitado de um código que nenhuma conhece fica guardado) e leitura da **nota fiscal (NFC-e)** para marcar o que foi comprado. **Preços:** copiar a lista para outros mercados (sem os preços), comparar os mercados nos mesmos produtos, selo de subiu/baixou desde a última vez, histórico e previsão de cada produto (dia da semana, parte do mês e época do ano mais baratos, e tendência; o dia vem do check, migração 0032) e quanto cada ida ao mercado economizou, contando só o que foi pego. Sem total da lista: só vale o que vai para o carrinho. **Lista da vez:** no Paguei, o que foi pego sai da lista e fica no **histórico de itens**, de onde volta com um toque (migração 0033). Depois do código de barras, a câmera já lê o preço na etiqueta; etiqueta da balança traz o valor do pacote no próprio código; e o painel do preço compara tamanhos pelo preço por kg, litro ou unidade. |
| **Financiamentos** | Casa, carro etc., em SAC ou Price, com amortização; a parcela entra na fatura do mês. Pode ficar numa casa compartilhada (Casas › Compartilhar com a casa): todos veem parcela e saldo devedor, só quem lançou muda, e numa casa sem divisão a parcela conta só para quem lançou (migração 0031). |
| **Resumo do mês** | Para onde foi o dinheiro. |
| **Ajustes** | Tema, idioma (português, inglês, espanhol), moeda, tutorial, dicas e versão instalada. No Android, procura e instala atualizações sozinho. |

## Estrutura do projeto

```
lib/
  main.dart                 inicialização, Supabase e tela de login
  app.dart                  MaterialApp, tema e idioma
  core/                     regras de negócio puras (sem Flutter), cobertas por testes
    money.dart              valores em centavos, formatação R$
    year_month.dart         mês de referência (YYYY-MM)
    billing.dart            fatura da compra e número da parcela
    month_summary.dart      totais do mês (fatura, saldo, reserva, vales)
  data/
    models/models.dart      UserSettings, Expense, OneOffExpense, Voucher, VoucherExpense, ShoppingItem
    repositories/           acesso aos dados (Supabase em tempo real ou em memória)
  state/providers.dart      providers Riverpod (mês selecionado, streams, resumo)
  features/                 uma pasta por tela
    auth/  expenses/  one_off/  vouchers/  shopping/  settings/  home/
  ui/                       tema (cores do protótipo), widgets do design e janela do desktop
supabase/migrations/        esquema do banco (tabelas, RLS, realtime)
test/                       testes das regras e da tela
```

As telas não falam com o banco diretamente: leem providers e chamam o repositório.
Trocar o Supabase por outro backend é só implementar `TableRepository`.

## Como rodar

### 1. Instalar o Flutter
Siga <https://docs.flutter.dev/get-started/install>. Neste PC ele está em `C:\src\flutter`
(adicione `C:\src\flutter\bin` ao PATH).

No Windows, para compilar o app **desktop** é preciso ativar o **Modo de Desenvolvedor**
(Configurações > Sistema > Para desenvolvedores), porque os plugins usam links simbólicos.

### 2. Modo demonstração (sem configurar nada)
```powershell
flutter run -d chrome
```
Sem as chaves do Supabase o app abre com dados só em memória — bom para testar a interface.

### 3. Sincronização em tempo real (Supabase)
1. Crie um projeto gratuito em <https://supabase.com>.
2. Em **SQL Editor**, rode os arquivos de `supabase/migrations` em ordem (`0001_init.sql`, `0002_extra_incomes.sql` e assim por diante, até o de número mais alto). Cada arquivo pode ser rodado de novo, mas a partir da `0013_seguranca_casas.sql` rode só os arquivos novos: se rodar um antigo de novo, rode depois todos os que vêm depois dele, porque os antigos trazem de volta regras de antes. Os testes de segurança do banco ficam em `supabase/tests` e rodam num Postgres descartável (`supabase/tests/run_tests.sh`), nunca no seu projeto.
3. Em **Project Settings > API**, copie a *Project URL* e a *anon/publishable key*.
4. Copie `env.example.json` para `env.json` e preencha. O `env.json` está no `.gitignore`.
5. Rode:
   ```powershell
   flutter run -d chrome --dart-define-from-file=env.json
   flutter run -d windows --dart-define-from-file=env.json
   flutter run -d <seu-celular> --dart-define-from-file=env.json
   ```
6. Entre com a conta Google (veja "Entrar com Google" abaixo) ou crie uma conta em *Authentication › Users › Add user* e entre com e-mail e senha. Use a mesma conta em todos os aparelhos.

> Se quiser entrar sem confirmar e-mail durante os testes: *Authentication > Providers > Email*,
> desative "Confirm email".

### Ativar as partes novas no Supabase

Algumas partes do app precisam de tabelas que vêm em arquivos `.sql` novos.
Enquanto o arquivo não roda, a parte aparece como "ainda não ativada" e o
resto do app funciona normalmente.

| Arquivo | Libera |
|---|---|
| `0005_financiamentos.sql` | Financiamentos |
| `0006_empresas.sql` | Empresas |
| `0007_mercados.sql` | Mercados na lista de compras (rode depois da 0006) |

No painel do Supabase: **SQL Editor › New query**, cole o arquivo inteiro e
clique em **Run**. Todos podem rodar de novo sem estragar nada. Depois, feche e
abra o app.

A leitura de nota fiscal **na versão web** usa a função `supabase/functions/nfce`
(o navegador não pode abrir o site da Sefaz direto). Publique em
**Edge Functions › Deploy a new function › Via Editor**, com o nome `nfce`,
colando o conteúdo de `index.ts`. Ela não usa nenhum segredo. No celular a
nota funciona sem ela.

A função só atende quem está logado, só abre links de NFC-e em sites `.gov.br`
(inclusive nos redirecionamentos) e aceita até 60 notas por pessoa e 3000 no
total por hora. Ela precisa da `0014_limite_nota_fiscal.sql`: sem essa
migração, a leitura de nota pela web responde que está indisponível.
Opcional: em **Edge Functions › Secrets**, crie `SPENDLE_ORIGINS` com o
endereço do app web (ex.: `https://seunome.github.io`) para só ele poder chamar
a função pelo navegador. Testes: `NFCE_TEST=1 deno test --allow-env supabase/functions/nfce`.

### Builds
```powershell
flutter build web --dart-define-from-file=env.json        # pasta build/web (hospede em Vercel, Netlify, GitHub Pages...)
flutter build apk --dart-define-from-file=env.json        # Android
flutter build windows --dart-define-from-file=env.json    # Windows
flutter build ios --dart-define-from-file=env.json        # iOS (precisa de um Mac)
```

### Testes
```powershell
flutter analyze
flutter test
```

## Publicação (link fixo + APK)

A cada envio para a branch `main`, o GitHub Actions (`.github/workflows/publicar.yml`):

1. roda os testes;
2. compila o **APK** Android (assinado, código ofuscado) e o **site**;
3. publica o site no **GitHub Pages**: <https://richardbryanlr.github.io/Spendle>;
4. cria uma **Release** com o APK. O link fixo
   <https://github.com/RichardBryanlr/Spendle/releases/latest/download/spendle.apk>
   sempre baixa a versão mais nova.

O app Android lê `version.json` no site ao abrir. Se houver versão nova, ele
baixa o APK sozinho, em segundo plano, e pergunta se pode instalar. A
instalação é feita pelo próprio app (`UpdateInstaller.kt`), sem navegador:

- na primeira vez, o Android pede para liberar o Spendle a instalar apps
  (*Permitir desta fonte*); isso é feito uma vez só;
- no Android 12 ou mais novo, as atualizações seguintes instalam sem tela de
  confirmação; o app fecha e é só abrir de novo;
- se algo falhar, o app oferece baixar pelo navegador, como antes.

O aviso de "desenvolvedor não verificado" do Android (no Brasil desde 30/09/2026)
não depende do código: some quando o app `com.spendle.spendle` e a chave de
assinatura são registrados no Android Developer Console (conta de distribuição
limitada, grátis).

### Entrar com Google

A tela de login tem **Entrar com Google**: na primeira vez, cria a conta da
pessoa sozinha. O e-mail e senha continuam valendo para contas criadas no
painel. Cada plataforma volta do Google por um endereço diferente
(`lib/features/auth/google_login.dart`):

| Onde | Endereço de volta |
|---|---|
| Site | o próprio site, ex.: `https://richardbryanlr.github.io/Spendle/` |
| Android | `com.spendle.spendle://login-callback` |
| Windows (e Linux) | `http://127.0.0.1:43823/login` (um servidor só no computador, aberto enquanto espera o navegador) |

Configuração (uma vez):

1. **Google Cloud** (<https://console.cloud.google.com>): crie um projeto;
   em *Google Auth Platform › Branding* preencha nome do app e e-mail; em
   *Audience* escolha *External*; em *Clients › Create client* escolha
   *Web application* e, em *Authorized redirect URIs*, cole o *Callback URL*
   que aparece no Supabase (passo 2), no formato
   `https://<seu-projeto>.supabase.co/auth/v1/callback`. Copie o *Client ID*
   e o *Client secret*.
2. **Supabase › Authentication › Sign In / Providers › Google**: ligue,
   cole o *Client ID* e o *Client secret* e salve.
3. **Supabase › Authentication › URL Configuration**: em *Site URL* coloque o
   endereço do site; em *Redirect URLs* adicione os três endereços da tabela.
4. Quem pode entrar: o Google cria contas só com *Allow new users to sign up*
   ligado (*Authentication › Sign In / Providers*). Desligado, só entra quem
   já tem conta, e o app avisa "Esta conta ainda não tem acesso ao Spendle".

Enquanto o app do Google estiver em *Testing*, só os e-mails da lista *Test
users* (até 100) conseguem passar pela tela do Google. Se a conta Google tiver
o mesmo e-mail de uma conta que já existe, o Supabase junta as duas.

Uma versão publicada sem as chaves do Supabase não abre (o modo
demonstração só existe em desenvolvimento, ou com `--dart-define=SPENDLE_DEMO=true`).

### Configuração (uma vez)

| Segredo do repositório | De onde vem |
|---|---|
| `SUPABASE_URL`, `SUPABASE_ANON_KEY` | Supabase › Project Settings › API (URL e chave *publishable/anon*) |
| `ANDROID_KEYSTORE_*`, `ANDROID_KEY_ALIAS` | `python tool/criar_chave_android.py` (gera a chave e envia sozinho) |

Para gravar um segredo: `gh secret set NOME` e cole o valor quando pedir.
Os segredos ficam ocultos mesmo com o repositório público.

**Guarde a pasta `Documentos/Spendle-chave-android`**: sem a mesma chave, os
celulares não instalam as próximas versões por cima da atual.

### Proteger o repositório (antes de abrir ao público)

Quem conseguir publicar na `main` consegue mandar uma versão nova para todos
os celulares, então estas configurações valem mais que qualquer código:

1. **Verificação em duas etapas** na sua conta do GitHub (*Settings ›
   Password and authentication*), de preferência com app autenticador ou
   chave de segurança.
2. **Proteger a `main`** (*Settings › Rules › Rulesets › New branch
   ruleset*, alvo `main`): exigir pull request (com 0 aprovações, já que só
   você mantém o projeto, ou com você na lista de *bypass*), exigir o check
   `testes`, bloquear *force push* e exclusão da branch.
3. **Aprovar cada publicação** (*Settings › Environments › github-pages*):
   em *Required reviewers* coloque a sua conta e, em *Deployment branches*,
   deixe só a `main`. Depois, mova os segredos `ANDROID_KEYSTORE_*` e
   `ANDROID_KEY_ALIAS` de *Repository secrets* para *Environment secrets*
   desse mesmo ambiente (crie com os mesmos nomes e apague os antigos). Assim
   a chave do APK só aparece para o Publicar, na `main`, depois do seu
   clique; um workflow enviado em outra branch não consegue lê-la.
4. **Avisos de segurança** (*Settings › Advanced Security*, que em algumas
   contas aparece como *Code security*): ligue *Secret scanning*, *Push
   protection*, *Dependabot alerts* e *Private vulnerability reporting* (é
   por ele que chegam os avisos do `SECURITY.md`).
5. **Ações do GitHub** (*Settings › Actions › General*): em *Fork pull request
   workflows*, exigir aprovação para quem contribui pela primeira vez, e
   deixar o `GITHUB_TOKEN` só com leitura por padrão (o Publicar pede o que
   precisa).
6. **Cópia da chave do Android** fora do computador (pendrive ou cofre de
   senhas). A chave não pode ser trocada nos celulares que já têm o app:
   uma chave nova só é aceita por cima se a versão vier assinada também pela
   antiga (rotação com `apksigner rotate`). Por isso ela não pode vazar.

## Privacidade e LGPD

- **Ajustes › Privacidade** tem *Baixar meus dados* (um arquivo JSON com tudo
  o que a conta lançou, mais as compras das notificações guardadas no
  aparelho) e *Excluir a conta*, que pede para digitar EXCLUIR.
- As duas usam a `0015_conta_e_dados.sql`, que precisa da `0013` rodada antes:
  é ela que deixa na casa compartilhada o que a pessoa lançou ali, em vez de
  apagar junto com a conta.
- Sair da conta apaga do aparelho a cópia offline e as compras lidas das
  notificações.
- `web/privacidade.html`, `web/termos.html` e `web/excluir-conta.html` vão
  para o site junto com o app, e os links em Ajustes só aparecem quando o app
  é compilado com `SITE_URL`. O endereço `.../excluir-conta.html` é o que o
  Google Play pede para exclusão de conta. Ao mudar o que o app guarda ou com
  quem divide, atualize a política e a data no topo.

## Muita gente usando (limites do Supabase)

Conferido em dezembro de 2026 nas páginas de preços e de limites do Supabase.
Os números mudam; confira antes de decidir.

**Cadastro.** As contas novas vêm pelo login com Google (veja "Entrar com
Google"). Se um dia houver cadastro por e-mail ou "esqueci a senha",
configure um SMTP próprio em Authentication > Emails: o e-mail que vem com o Supabase manda só **2
e-mails por hora** no projeto inteiro, em qualquer plano, e isso trava
confirmação de cadastro e troca de senha.

**O banco.** A migração 0016 (rode de novo se rodar alguma migração antiga
depois dela) deixa as regras de acesso das casas e metas
usarem índice. Num teste local com 20 mil contas e 1 milhão de despesas,
abrir a lista de despesas caiu de 176 ms para menos de 1 ms por pessoa.
Sem ela, o tempo cresce com o número total de pessoas em casas.

**Tempo real.** Cada aparelho com o app aberto é uma conexão. O Supabase
confere cada mudança contra cada pessoa que escuta aquela tabela, numa fila
só. As tabelas só pessoais (cartões, empresas, receitas extras,
financiamentos, produtos, benefícios e ajustes) agora são escutadas com
filtro pela conta. As tabelas das casas (despesas, gastos, vales, compras,
mercados) e das metas continuam sem filtro, porque juntam linhas de várias
pessoas; ali a 0016 deixa cada conferência barata. O Supabase sugere trocar
para Broadcast acima de umas 3.000 pessoas conectadas escutando as mesmas
mudanças.

**Tráfego.** Ao abrir, e cada vez que a conexão em tempo real cai e volta,
o app baixa de novo todas as linhas da conta. O tráfego por mês fica perto
de (aberturas e reconexões por mês) x (tamanho dos dados de uma conta).

| | Grátis | Pro (a partir de US$ 25/mês) |
|---|---|---|
| Pausa por falta de uso | depois de 1 semana | não pausa |
| Cópia de segurança | não tem | diária, guardada 7 dias |
| Banco | 500 MB | 8 GB, depois US$ 0,125/GB |
| Tráfego (egress) | 5 GB | 250 GB, depois US$ 0,09/GB |
| Pessoas ativas no mês | 50 mil | 100 mil |
| Conexões em tempo real ao mesmo tempo | 200 | 500 incluídas; até 10 mil com o limite de gastos desligado |
| Mensagens em tempo real | 2 milhões/mês, 100/s | 5 milhões/mês; até 2.500/s com o limite de gastos desligado |
| Chamadas de funções (nota fiscal na web) | 500 mil | 2 milhões |

Para um lançamento aberto, o que mais pesa no plano grátis é não ter cópia
de segurança e o limite de 200 aparelhos com o app aberto ao mesmo tempo.
Acompanhe em Reports e em Database > Advisors (o Performance Advisor aponta
consultas lentas e índices faltando).

## O que mudou em relação ao protótipo (PySide6)

O protótipo era um único arquivo `Spendle.py` com ~5.500 linhas. Bugs corrigidos na reescrita:

- **Parcelas**: a conta da fatura estava copiada em 4 lugares com diferenças, o que causava
  "contagem começa em 0" e "compra depois do dia 21 não vai para o mês seguinte".
  Agora existe uma única função (`core/billing.dart`) com testes.
- **Valores como texto**: valores eram salvos como `"R$ 1.234,56"` e convertidos com regras
  diferentes em cada tela (sinal negativo podia se perder). Agora tudo é centavos inteiros.
- **Gastos com vale duplicados**: eram salvos duas vezes (no mês exibido e no mês atual).
- **Vales**: a cobertura era descoberta procurando números no texto do combo; agora o gasto
  guarda o id do vale.
- **Dia de fechamento fixo em 21** → configurável.
- **Caminhos fixos** (`C:\Spendle\...`) → dados na nuvem, por usuário.
- **Erros silenciosos** (`except Exception: pass` em todo lugar) → erros de gravação aparecem
  para o usuário.
- **Método `_change_to_next_month` definido duas vezes** e um timer recalculando a tela a cada
  250 ms → recálculo só quando os dados mudam.
- **Campo de valor**: digitar com o cursor no meio do texto embaralhava os dígitos; agora
  eles sempre entram pela direita, como no protótipo.
- **Excluir** agora pede confirmação. Excluir uma despesa recorrente encerra a partir do mês
  exibido, sem apagar o histórico dos meses anteriores.

## Próximos passos

- Usar automaticamente a sobra do mês anterior no saldo atual
- Metas e porcentagem atingida
- Saldo por conta bancária
- Histórico de preços de produtos com gráfico
- Esqueci minha senha
- Atualização automática no Windows

## Licença

Código disponível para consulta, **todos os direitos reservados**. Usar as
versões oficiais é gratuito; modificar, redistribuir ou usar comercialmente
exige autorização prévia e por escrito do autor, que pode cobrar uma
porcentagem. Veja [LICENSE](LICENSE).
