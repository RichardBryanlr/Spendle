/// Valor de cada parcela a partir do total da dívida.
///
/// Cada mês guarda um valor só, então a parcela é o total dividido e
/// arredondado para o centavo mais próximo; a soma das parcelas pode ficar
/// alguns centavos acima ou abaixo do total (no máximo meio centavo por
/// parcela).
int installmentFromTotal(int totalCents, int installments) =>
    installments <= 1 ? totalCents : (totalCents / installments).round();
