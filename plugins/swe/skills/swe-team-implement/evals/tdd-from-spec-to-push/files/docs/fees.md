# Shipping fee

Add `shipping_fee(weight_kg, express=False)` to the `shipping` package. It returns the fee in cents.

| Parcel weight | Fee (cents) |
|---|---|
| up to 1 kg | 500 |
| 1 kg to 5 kg | 900 |
| 5 kg to 20 kg | 1800 |

Express delivery costs 50% more.
Heavier parcels are not accepted.
