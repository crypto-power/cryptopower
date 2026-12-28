package instantswap

import (
	"github.com/asdine/storm"
	api "github.com/crypto-power/instantswap/instantswap"
	"path/filepath"
	"testing"
)

type orderProvider struct{ api.IDExchange }

func (orderProvider) CreateOrder(p api.CreateOrder) (api.CreateResultInfo, error) {
	return api.CreateResultInfo{UUID: "order", DepositAddress: "provider", Destination: p.Destination}, nil
}
func TestRefundAddressPersistence(t *testing.T) {
	db, err := storm.Open(filepath.Join(t.TempDir(), "orders.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	service, err := NewInstantSwap(db)
	if err != nil {
		t.Fatal(err)
	}
	_, err = service.CreateOrder(orderProvider{}, Order{RefundAddress: "wallet", DestinationAddress: "destination"})
	if err != nil {
		t.Fatal(err)
	}
	saved, err := service.GetOrderByUUIDRaw("order")
	if err != nil {
		t.Fatal(err)
	}
	if saved.DepositAddress != "provider" || saved.RefundAddress != "wallet" || saved.DestinationAddress != "destination" {
		t.Fatal("order addresses changed")
	}
}

func TestOrderPersistenceFailure(t *testing.T) {
	db, err := storm.Open(filepath.Join(t.TempDir(), "orders.db"))
	if err != nil {
		t.Fatal(err)
	}
	service, err := NewInstantSwap(db)
	if err != nil {
		t.Fatal(err)
	}
	if err := db.Close(); err != nil {
		t.Fatal(err)
	}
	order, err := service.CreateOrder(orderProvider{}, Order{})
	if order != nil || err == nil {
		t.Fatal("missing persistence failure")
	}
}

func TestRejectChangedConversionBeforeSave(t *testing.T) {
	db, err := storm.Open(filepath.Join(t.TempDir(), "orders.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	service, err := NewInstantSwap(db)
	if err != nil {
		t.Fatal(err)
	}
	_, err = service.CreateCheckedOrder(orderProvider{}, Order{}, func(*Order) error { return storm.ErrNotFound })
	if err == nil {
		t.Fatal("accepted rejected order")
	}
	if _, err = service.GetOrderByUUIDRaw("order"); err != storm.ErrNotFound {
		t.Fatal("unexpected saved order", err)
	}
}
