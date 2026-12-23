package chains

import (
	"context"
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"errors"
	"strconv"

	sol "github.com/gagliardetto/solana-go"
	ata "github.com/gagliardetto/solana-go/programs/associated-token-account"
	"github.com/gagliardetto/solana-go/programs/system"
	"github.com/gagliardetto/solana-go/programs/token"
)

// Tidepool's six-decimal Devnet fixture is separate from mainnet USDT.
var devnetMint = sol.MustPublicKeyFromBase58("H9ERDhrU8KDeXkMna2Lw6hYJT3LSyhvypiktDc6zmoeJ")

func (c Client) solMint() sol.PublicKey {
	if c.testnet {
		return devnetMint
	}
	return mint
}

var mint = sol.MustPublicKeyFromBase58("Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB")

func (c Client) rpc(ctx context.Context, method string, args []any, result any) error {
	var reply struct {
		Result json.RawMessage
		Error  json.RawMessage
	}
	if err := post(ctx, c.SOLURL, params{"jsonrpc": "2.0", "id": 1, "method": method, "params": args}, &reply); err != nil {
		return err
	}
	if len(reply.Error) > 0 || string(reply.Result) == "null" || json.Unmarshal(reply.Result, result) != nil {
		return unavailable
	}
	return nil
}
func solWallet(address string) (sol.PublicKey, error) {
	if len(address) > 44 {
		return sol.PublicKey{}, invalid
	}
	p, err := sol.PublicKeyFromBase58(address)
	if err != nil || p.IsZero() || !p.IsOnCurve() {
		return sol.PublicKey{}, errors.New("enter a Solana wallet address, not a token account or program")
	}
	return p, nil
}

func (c Client) solBalance(ctx context.Context, address string) (Balance, error) {
	from, err := solWallet(address)
	if err != nil {
		return Balance{}, err
	}
	var balance struct{ Value *uint64 }
	if c.rpc(ctx, "getBalance", []any{address, params{"commitment": "confirmed"}}, &balance) != nil || balance.Value == nil {
		return Balance{}, unavailable
	}
	account, _, err := sol.FindAssociatedTokenAddress(from, c.solMint())
	if err != nil {
		return Balance{}, err
	}
	units, err := c.usdtAmount(ctx, account, address)
	if err != nil {
		return Balance{}, err
	}
	return Balance{format(*balance.Value, SOL), format(units, USDT)}, nil
}

func (c Client) usdtAmount(ctx context.Context, account sol.PublicKey, address string) (uint64, error) {
	var tokens struct{ Value json.RawMessage }
	if c.rpc(ctx, "getAccountInfo", []any{account.String(), params{"encoding": "jsonParsed", "commitment": "confirmed"}}, &tokens) != nil {
		return 0, unavailable
	}
	var units uint64
	if string(tokens.Value) != "null" {
		var data struct {
			Owner string
			Data  struct {
				Parsed struct {
					Info struct {
						Mint, Owner string
						TokenAmount struct {
							Amount   string
							Decimals int
						}
					}
				}
			}
		}
		if json.Unmarshal(tokens.Value, &data) != nil {
			return 0, unavailable
		}
		info := data.Data.Parsed.Info
		if info.Owner != address {
			return 0, errors.New("USDT token account owner mismatch. Do not transfer USDT to this address")
		}
		if data.Owner != sol.TokenProgramID.String() || info.Mint != c.solMint().String() || info.TokenAmount.Decimals != 6 {
			return 0, unavailable
		}
		parsed, err := strconv.ParseUint(info.TokenAmount.Amount, 10, 64)
		if err != nil {
			return 0, unavailable
		}
		units = parsed
	}
	return units, nil
}

func (c Client) solPrepare(ctx context.Context, r *Review, n uint64) error {
	from, err := solWallet(r.From)
	if err != nil {
		return err
	}
	to, err := solWallet(r.To)
	if err != nil {
		return err
	}
	var dest struct{ Value json.RawMessage }
	if c.rpc(ctx, "getAccountInfo", []any{r.To, params{"encoding": "base64", "dataSlice": params{"offset": 0, "length": 0}}}, &dest) != nil {
		return unavailable
	}
	if string(dest.Value) != "null" {
		var owner struct {
			Owner      string
			Executable bool
		}
		if json.Unmarshal(dest.Value, &owner) != nil || owner.Executable || owner.Owner != sol.SystemProgramID.String() {
			return errors.New("recipient must be a Solana system wallet")
		}
	}
	var instructions []sol.Instruction
	if r.Asset == SOL {
		instructions = []sol.Instruction{system.NewTransferInstruction(n, from, to).Build()}
	} else {
		src, _, err := sol.FindAssociatedTokenAddress(from, c.solMint())
		if err != nil {
			return err
		}
		dst, _, err := sol.FindAssociatedTokenAddress(to, c.solMint())
		if err != nil {
			return err
		}
		if _, err := c.usdtAmount(ctx, dst, r.To); err != nil {
			return err
		}
		create, err := ata.NewCreateIdempotentInstruction(from, to, c.solMint()).ValidateAndBuild()
		if err != nil {
			return err
		}
		instructions = []sol.Instruction{create, token.NewTransferCheckedInstruction(n, 6, src, c.solMint(), dst, from, nil).Build()}
	}
	var latest struct{ Value struct{ Blockhash string } }
	if c.rpc(ctx, "getLatestBlockhash", []any{params{"commitment": "confirmed"}}, &latest) != nil {
		return unavailable
	}
	block, err := sol.HashFromBase58(latest.Value.Blockhash)
	if err != nil || block == (sol.Hash{}) {
		return unavailable
	}
	tx, err := sol.NewTransaction(instructions, block, sol.TransactionPayer(from))
	if err != nil {
		return err
	}
	if tx.Message.Header.NumRequiredSignatures != 1 || tx.Message.AccountKeys[0] != from {
		return invalid
	}
	r.payload, err = tx.Message.MarshalBinary()
	if err != nil {
		return err
	}
	var fee struct{ Value *uint64 }
	if c.rpc(ctx, "getFeeForMessage", []any{base64.StdEncoding.EncodeToString(r.payload), params{"commitment": "confirmed"}}, &fee) != nil || fee.Value == nil {
		return unavailable
	}
	r.Fee = "Network fee " + format(*fee.Value, SOL) + " SOL"
	if r.Asset == USDT {
		var rent uint64
		if c.rpc(ctx, "getMinimumBalanceForRentExemption", []any{165}, &rent) != nil || rent == 0 {
			return unavailable
		}
		r.Fee += ". Creating a missing recipient token account costs an additional " + format(rent, SOL) + " SOL."
	}
	return nil
}
func (c Client) solSend(ctx context.Context, r *Review, key []byte) (Submission, error) {
	sig := ed25519.Sign(key, r.payload)
	id := sol.SignatureFromBytes(sig).String()
	// Legacy transaction with exactly one signature.
	wire := append(append([]byte{1}, sig...), r.payload...)
	var result string
	err := c.rpc(ctx, "sendTransaction", []any{base64.StdEncoding.EncodeToString(wire), params{"encoding": "base64", "skipPreflight": false, "preflightCommitment": "confirmed"}}, &result)
	return submitted(id, err == nil && result == id), nil
}
