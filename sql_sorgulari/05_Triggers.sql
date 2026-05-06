-- ************************************************************
-- PROJE: YEMEK SIPARIS SISTEMI
-- DOSYA: 05_Triggers.sql
-- ICERIK: Otomatik Isleyis Tetikleyicileri (Triggers)
-- ************************************************************

use YemekSiparisDB;
GO

-- TRIGGER 1: trg_OtomatikHavuzGuncelle
-- Bagis yapildiginda merkezi havuzu guncel tutar.
create trigger trg_OtomatikHavuzGuncelle
on Bagislar
after insert
as
begin
    set nocount on;
    declare @GelenTutar decimal(10,2);
    select @GelenTutar = isnull(sum(Miktar), 0) from inserted;

    update AskidaYemekHavuzu
    set ToplamBakiye  = ToplamBakiye + @GelenTutar,
        ToplamBagis   = ToplamBagis + (select count(*) from inserted),
        SonGuncelleme = getdate()
    where HavuzID = 1;
end;
GO

-- TRIGGER 2: trg_AskidaSiparisKontrol
-- Askida yemek odemelerinde bakiyeyi kontrol eder ve duser.
create trigger trg_AskidaSiparisKontrol
on Odemeler
after insert
as
begin
    set nocount on;

    if not exists (select 1 from inserted where OdemeYontemi = 'AskidaYemek')
        return;

    declare @ToplamGerekli decimal(12,2);
    declare @HavuzBakiye decimal(12,2);

    select @ToplamGerekli = isnull(sum(S.ToplamTutar), 0)
    from inserted I
    join Siparisler S on S.SiparisID = I.SiparisID
    where I.OdemeYontemi = 'AskidaYemek';

    select @HavuzBakiye = ToplamBakiye
    from AskidaYemekHavuzu
    where HavuzID = 1;

    if @HavuzBakiye < @ToplamGerekli
    begin
        raiserror ('Hata: Havuzda yeterli bakiye yok!', 16, 1);
        rollback transaction;
        return;
    end;

    update AskidaYemekHavuzu
    set ToplamBakiye         = ToplamBakiye - @ToplamGerekli,
        ToplamKullanimSayisi = ToplamKullanimSayisi + (
            select count(*) from inserted where OdemeYontemi = 'AskidaYemek'
        ),
        SonGuncelleme        = getdate()
    where HavuzID = 1;

    insert into AskidaSiparisler (MusteriID, SiparisID, KullanilanMiktar)
    select
        S.MusteriID,
        S.SiparisID,
        S.ToplamTutar
    from inserted I
    join Siparisler S on S.SiparisID = I.SiparisID
    where I.OdemeYontemi = 'AskidaYemek';
end;
GO

-- TRIGGER 3: trg_SiparisTamamlandigindaCiro
-- Siparis teslim edildiginde restoran cirosunu ve kurye durumunu gunceller.
create trigger trg_SiparisTamamlandigindaCiro
on Siparisler
after update
as
begin
    set nocount on;

    ;with TeslimEdilenler as (
        select
            i.RestoranID,
            i.KuryeID,
            i.ToplamTutar
        from inserted i
        join deleted d on i.SiparisID = d.SiparisID
        where i.Durum = 'Teslim Edildi'
          and d.Durum <> 'Teslim Edildi'
    )
    update R
    set R.ToplamCiro = R.ToplamCiro + T.CiroArtisi
    from Restoranlar R
    join (
        select RestoranID, sum(ToplamTutar) as CiroArtisi
        from TeslimEdilenler
        group by RestoranID
    ) T on T.RestoranID = R.RestoranID;

    update K
    set K.IsAvailable = 1
    from Kuryeler K
    where exists (
        select 1
        from inserted i
        join deleted d on i.SiparisID = d.SiparisID
        where i.Durum = 'Teslim Edildi'
          and d.Durum <> 'Teslim Edildi'
          and i.KuryeID = K.KuryeID
    );
end;
GO

-- TRIGGER 4: trg_PuanHesapla
-- Yeni yorum geldiginde restoranin ortalama puanini gunceller.
create trigger trg_PuanHesapla
on Yorumlar
after insert
as
begin
    set nocount on;

    ;with HedefRestoranlar as (
        select distinct RestoranID
        from inserted
    ),
    PuanOrtalamalari as (
        select
            Y.RestoranID,
            avg(cast(Y.Puan as decimal(5,2))) as OrtalamaPuan
        from Yorumlar Y
        join HedefRestoranlar H on H.RestoranID = Y.RestoranID
        where Y.IsActive = 1
        group by Y.RestoranID
    )
    update R
    set R.OrtalamaPuan = P.OrtalamaPuan
    from Restoranlar R
    join PuanOrtalamalari P on P.RestoranID = R.RestoranID;
end;
GO
