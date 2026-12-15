/// Valor de cada parcela a partir do total da dívida: o total dividido,
/// arredondado para baixo no centavo. Os centavos que sobram vão para a
/// última parcela ([lastInstallmentFromTotal]), e a soma bate com o total.
int installmentFromTotal(int totalCents, int installments) =>
    installments <= 1 ? totalCents : totalCents ~/ installments;

/// Última parcela de um total dividido em [installments]: a parcela normal
/// mais os centavos que sobraram.
int lastInstallmentFromTotal(int totalCents, int installments) =>
    totalCents -
    installmentFromTotal(totalCents, installments) * (installments - 1);
