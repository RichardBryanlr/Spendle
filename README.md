# Spendle

Controle financeiro pessoal que roda em **Android, iOS, Windows, macOS, Linux e Web**
com os dados **sincronizados em tempo real**: o que você muda no celular aparece no
computador e na web na hora, e vice-versa.

- **Flutter** (um único código para todas as plataformas)
- **Supabase** (Postgres + login + Realtime)
- **Riverpod** (estado)

## Design

O visual segue o protótipo original em PySide6: janela branca arredondada de ~480 px,
fonte **Comfortaa**, botões redondos roxos com os **ícones SVG originais**
(`assets/icons`), pílulas de valor, área cinza com linhas brancas editáveis direto na
linha, diálogos brancos com fundo desfocado e os 4 temas (Spendle, Dark mode,
Dark Spendle, Sakura). No celular a janela ocupa a tela inteira; no desktop e na web
ela aparece centralizada como no protótipo.

## Funcionalidades

| Onde | O que faz |
|------|-----------|
| **Janela principal** | Salário, Reserva Livre (com lápis), abas *Despesas mensais* / *Gastos Avulsos*, Fatura com bolinha de status (verde, amarela ≥ 95% do salário, vermelha com saldo negativo), botão (+) e Saldo. Linhas: nome, valor, parcela (`2/10` ou `-`), círculo de pago, engrenagem (parcelas) e lixeira. Meses passados ficam cinza e só leitura. |
| **Engrenagem** | Editar Salário, Alterar Tema, Definir fechamento da fatura (antes fixo no dia 21), Sair da conta. |
| **Carrinho** | Compras Relacionadas a Vales (gastos por tipo e data, Total e *A completar* — o que passa dos vales entra na fatura), Lista de compras, Gerenciar Vales. |
| **Receita extra** (botão de dinheiro) | Valor extra do mês somado ao salário. |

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
2. Em **SQL Editor**, rode os arquivos de `supabase/migrations` em ordem (`0001_init.sql`, `0002_extra_incomes.sql` e assim por diante, até `0005_financiamentos.sql`).
3. Em **Project Settings > API**, copie a *Project URL* e a *anon/publishable key*.
4. Copie `env.example.json` para `env.json` e preencha. O `env.json` está no `.gitignore`.
5. Rode:
   ```powershell
   flutter run -d chrome --dart-define-from-file=env.json
   flutter run -d windows --dart-define-from-file=env.json
   flutter run -d <seu-celular> --dart-define-from-file=env.json
   ```
6. Crie a conta na tela de login e entre com a mesma conta em todos os aparelhos.

> Se quiser entrar sem confirmar e-mail durante os testes: *Authentication > Providers > Email*,
> desative "Confirm email".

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

**Acesso restrito (fase de testes):** o app não tem cadastro. No Supabase,
desligue *Authentication › Sign In / Providers › Allow new users to sign up* e
crie a sua conta em *Authentication › Users › Add user*. Só contas criadas por
você entram. Uma versão publicada sem as chaves do Supabase não abre (o modo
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

## Próximos passos (backlog do protótipo)
- Usar automaticamente a sobra do mês anterior no saldo atual
- Metas e porcentagem atingida
- Saldo por conta bancária
- Histórico de preços de produtos com gráfico
- Seleção múltipla para excluir

## Licença

Código disponível para consulta, **todos os direitos reservados**. Usar as
versões oficiais é gratuito; modificar, redistribuir ou usar comercialmente
exige autorização prévia e por escrito do autor, que pode cobrar uma
porcentagem. Veja [LICENSE](LICENSE).
