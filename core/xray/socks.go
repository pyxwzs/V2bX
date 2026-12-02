package xray

import (
	"context"
	"encoding/json"
	"fmt"
	"reflect"
	"unsafe"

	"github.com/InazumaV/V2bX/api/panel"
	"github.com/InazumaV/V2bX/common/format"
	"github.com/InazumaV/V2bX/conf"
	"github.com/xtls/xray-core/common/protocol"
	"github.com/xtls/xray-core/common/serial"
	coreConf "github.com/xtls/xray-core/infra/conf"
	"github.com/xtls/xray-core/proxy"
	"github.com/xtls/xray-core/proxy/socks"
)

func buildSocks(_ *conf.Options, inbound *coreConf.InboundDetourConfig) error {
	inbound.Protocol = "socks"
	// Keep a non-empty accounts list so Xray builds a shared mutable Accounts map
	// (empty accounts stay nil and block dynamic user updates / HTTP fallback auth).
	settings := &coreConf.SocksServerConfig{
		AuthMethod: coreConf.AuthMethodUserPass,
		UDP:        true,
		Accounts: []*coreConf.SocksAccount{
			{Username: "__v2bx_socks_placeholder__", Password: "__v2bx_socks_placeholder__"},
		},
	}
	s, err := json.Marshal(settings)
	if err != nil {
		return fmt.Errorf("marshal socks settings error: %s", err)
	}
	inbound.Settings = (*json.RawMessage)(&s)
	t := coreConf.TransportProtocol("tcp")
	inbound.StreamSetting = &coreConf.StreamConfig{Network: &t}
	return nil
}

func buildSocksUsers(tag string, userInfo []panel.UserInfo) []*protocol.User {
	users := make([]*protocol.User, len(userInfo))
	for i := range userInfo {
		account := &socks.Account{
			Username: userInfo[i].Uuid,
			Password: userInfo[i].Uuid,
		}
		users[i] = &protocol.User{
			Level:   0,
			Email:   format.UserTag(tag, userInfo[i].Uuid),
			Account: serial.ToTypedMessage(account),
		}
	}
	return users
}

// socksAccounts returns the mutable username/password map of an Xray socks inbound.
// Xray socks does not implement proxy.UserManager; accounts live on ServerConfig.
func socksAccounts(inbound proxy.Inbound) (map[string]string, error) {
	v := reflect.ValueOf(inbound)
	if v.Kind() != reflect.Ptr || v.IsNil() {
		return nil, fmt.Errorf("socks inbound is not a pointer")
	}
	field := v.Elem().FieldByName("config")
	if !field.IsValid() || field.Kind() != reflect.Ptr || field.IsNil() {
		return nil, fmt.Errorf("socks inbound config not found")
	}
	cfg := *(**socks.ServerConfig)(unsafe.Pointer(field.UnsafeAddr()))
	if cfg.Accounts == nil {
		cfg.Accounts = make(map[string]string)
	}
	return cfg.Accounts, nil
}

func (c *Xray) addSocksUsers(tag string, users []panel.UserInfo) (int, error) {
	ctx := context.Background()
	man, err := c.GetUserManager(tag)
	if err == nil {
		// Prefer native UserManager when available (future xray versions).
		built := buildSocksUsers(tag, users)
		for _, u := range built {
			mUser, err := u.ToMemoryUser()
			if err != nil {
				return 0, err
			}
			if err = man.AddUser(ctx, mUser); err != nil {
				return 0, err
			}
		}
		return len(users), nil
	}

	handler, err := c.ihm.GetHandler(ctx, tag)
	if err != nil {
		return 0, fmt.Errorf("no such inbound tag: %s", err)
	}
	getter, ok := handler.(proxy.GetInbound)
	if !ok {
		return 0, fmt.Errorf("handler %s is not implement proxy.GetInbound", tag)
	}
	accounts, err := socksAccounts(getter.GetInbound())
	if err != nil {
		return 0, err
	}
	for i := range users {
		accounts[users[i].Uuid] = users[i].Uuid
	}
	delete(accounts, "__v2bx_socks_placeholder__")
	return len(users), nil
}

func (c *Xray) delSocksUsers(tag string, users []panel.UserInfo) error {
	ctx := context.Background()
	man, err := c.GetUserManager(tag)
	if err == nil {
		for i := range users {
			if err = man.RemoveUser(ctx, format.UserTag(tag, users[i].Uuid)); err != nil {
				return err
			}
		}
		return nil
	}

	handler, err := c.ihm.GetHandler(ctx, tag)
	if err != nil {
		return fmt.Errorf("no such inbound tag: %s", err)
	}
	getter, ok := handler.(proxy.GetInbound)
	if !ok {
		return fmt.Errorf("handler %s is not implement proxy.GetInbound", tag)
	}
	accounts, err := socksAccounts(getter.GetInbound())
	if err != nil {
		return err
	}
	for i := range users {
		delete(accounts, users[i].Uuid)
	}
	return nil
}
