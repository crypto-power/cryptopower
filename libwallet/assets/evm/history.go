package evm

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"

	"github.com/ethereum/go-ethereum/common"
)

// Transfer holds only public outgoing transaction metadata. This local list
// is not a chain index and is not restored from a recovery phrase.
type Transfer struct {
	ChainID int64       `json:"chainId"`
	Hash    common.Hash `json:"hash"`
	Label   string      `json:"label"`
	State   string      `json:"state"`
}

func (v Vault) historyFile() string { return filepath.Join(filepath.Dir(v.File), "outgoing.json") }

func (v Vault) History() ([]Transfer, error) {
	var rows []Transfer
	data, err := os.ReadFile(v.historyFile())
	if errors.Is(err, os.ErrNotExist) {
		return []Transfer{}, nil
	}
	if err != nil || json.Unmarshal(data, &rows) != nil {
		return nil, errors.New("cannot load outgoing transfer history")
	}
	return rows, nil
}

func (v Vault) Remember(tx Transfer) error {
	rows, err := v.History()
	if err != nil {
		return err
	}
	for i, row := range rows {
		if tx.ChainID == row.ChainID && tx.Hash == row.Hash {
			rows[i].State = tx.State
			return writeJSON(v.historyFile(), rows, false)
		}
	}
	if tx.Label == "" {
		return nil
	}
	rows = append([]Transfer{tx}, rows...)
	return writeJSON(v.historyFile(), rows[:min(len(rows), 50)], false)
}
