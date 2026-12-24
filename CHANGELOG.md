# Changelog

Each `## <version>` section is also used as the update notes shown by the in-app updater.

## 1.0.0 — 尚未發佈

- 快門檢測：USB 直連（Canon、Nikon）與照片檔案讀取（需自行安裝 exiftool）。
- 型號壽命庫：Canon、Nikon、Sony、Fujifilm、Pentax、Ricoh 共 64 款機型的額定壽命（依公開資料整理，僅供參考）；資料庫外的機型不計算耗損比例。
- 檢測紀錄：搜尋、來源篩選、單筆刪除、CSV／JSON 匯出、同機身次數變化圖。
- 安全：USB 只送出讀取類指令（白名單強制）；exiftool 路徑與輸出皆有驗證與上限。
- Linux 版（GTK4，.deb）：同樣的版面與紀錄功能，照片檔案檢測；USB 直連為實驗性功能（透過 libgphoto2，僅讀取）。
- 此版本未經 Apple 簽章與公證，第一次開啟請在 Finder 按右鍵選「打開」。
