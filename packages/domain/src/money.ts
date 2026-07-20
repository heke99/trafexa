export interface Money {
  amountMinor: number;
  currency: string;
}

export function assertMoney(value: Money): Money {
  if (!Number.isSafeInteger(value.amountMinor)) {
    throw new Error("money_amount_must_be_safe_integer");
  }
  if (!/^[A-Z]{3}$/.test(value.currency)) {
    throw new Error("currency_must_be_iso_4217");
  }
  return value;
}
