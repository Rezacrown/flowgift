FlowGift adalah DeFi DApp di mana user menyimpan dana pokok (principal) mereka, lalu hasil (yield/profit) yang dihasilkan secara otomatis dialirkan ke pihak lain (beneficiary) yang mereka pilih.

Pokok tetap milik user dan bisa ditarik kapan saja.

Yield terkumpul di smart contract, lalu bisa diklaim oleh beneficiary kapan saja.

User bisa mengganti beneficiary kapan saja tanpa memindahkan pokoknya.

Semua proses otomatis, transparan, dan non-custodial.

Alur Dasar:

Deposit aset (mis. USDC) + tentukan beneficiary.

Dana masuk ke strategi (mis. Aave V3) untuk menghasilkan yield.

Harvest secara berkala: profit dihitung, dipotong fee kecil, sisanya dialokasikan ke beneficiary sesuai porsi (weight) shares.

Claim: Beneficiary klaim yield kapan saja.

Withdraw: User tarik kembali pokok (tidak memengaruhi yield yang sudah teralokasi).

Ciri Penting:

Menggunakan model accumulator untuk distribusi yield tanpa loop besar (gas efisien).

Shares ≈ principal (harga share stabil ~1).

Profit tidak menambah share user, hanya untuk beneficiary.

Mendukung multi-user & multi-beneficiary dengan 1 beneficiary per user (MVP).
