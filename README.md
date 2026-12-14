# Spendle

Controle financeiro pessoal que roda em **Android, iOS, Windows, macOS, Linux e Web**
com os dados **sincronizados em tempo real**: o que você muda no celular aparece no
computador e na web na hora, e vice-versa.

- **Flutter** (um único código para todas as plataformas)
- **Supabase** (Postgres + login + Realtime)
- **Riverpod** (estado)

## Funcionalidades

| Tela | O que faz |
|------|-----------|
| **Mês** | Despesas mensais (recorrentes ou parceladas), gastos avulsos, Fatura, Saldo e Reserva restante. Bolinha de status: verde, amarela (≥ 95% do salário) e vermelha (saldo negativo). Meses passados ficam só para leitura. |
| **Vales** | Gastos com vale agrupados por tipo, com total por grupo. O que passar do valor dos vales é somado à fatura. Cadastro dos vales. |
| **Compras** | Lista de compras do mês com preço, quantidade e "já peguei". |
| **Ajustes** | Salário, reserva, **dia de fechamento da fatura** (antes fixo em 21), tema (Spendle, Escuro, Spendle escuro, Sakura) e conta. |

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
  ui/                       tema e widgets reutilizáveis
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
2. Em **SQL Editor**, cole e rode `supabase/migrations/0001_init.sql`.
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
- **Excluir** agora pede confirmação. Excluir uma despesa recorrente encerra a partir do mês
  exibido, sem apagar o histórico dos meses anteriores.

## Próximos passos (backlog do protótipo)
- Usar automaticamente a sobra do mês anterior no saldo atual
- Metas e porcentagem atingida
- Saldo por conta bancária
- Histórico de preços de produtos com gráfico
- Seleção múltipla para excluir
