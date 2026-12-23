# Camera Shutter Count

相機快門次數與壽命檢測工具，提供 **macOS**（SwiftUI）與 **Linux**（GTK4）兩個版本，放在同一個 repo。

*Reads the shutter count of Canon, Nikon, Sony, Fujifilm, Pentax and Ricoh cameras from photo files or over USB, on macOS and Linux. The interface is in Traditional Chinese.*

> **尚未發佈正式版本。** 目前沒有可下載的安裝檔，請先[從原始碼建置](#從原始碼建置)。

[![Platform](https://img.shields.io/badge/Platform-macOS%2013%2B%20%7C%20Linux-blue.svg?style=flat-square)](#安裝)
[![Architecture](https://img.shields.io/badge/macOS-Universal%20(Apple%20Silicon%20%26%20Intel)-purple.svg?style=flat-square)](#安裝)
[![License](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

---

## 功能

- **照片檔案檢測**：拖曳或選取 CR3、CR2、NEF、ARW、RAF、DNG、JPG，讀出快門次數、機身型號與序號。需另外安裝 [exiftool](https://exiftool.org)（12.38 以上）；未安裝時程式會在畫面上引導安裝。
- **USB 直連（實驗性）**：
  - macOS：透過 ImageCaptureCore，Canon（標準屬性與 MPU 通道）與 Nikon。
  - Linux：透過 libgphoto2，僅在相機機型提供快門計數項目時可用。
  - 許多較新的機身不會經由 USB 回傳快門次數，這些請改用照片檔案。
- **型號壽命庫**：Canon、Nikon、Sony、Fujifilm、Pentax、Ricoh 共 64 款機型的原廠額定壽命。**資料庫外的機型只顯示次數，不計算耗損比例**，不會用猜的數字。
- **檢測紀錄**：搜尋、依來源篩選、單筆刪除、CSV／JSON 匯出、同一機身的次數變化圖（最多保留 500 筆）。
- **更新**：macOS 內建 Sparkle，每日檢查並在你同意後才安裝；Linux 預設不連網，在設定檔開啟後才會於啟動時查詢 GitHub 最新版並提示，不會自動下載安裝。

## 能讀到什麼，不能讀到什麼

| 項目 | 說明 |
| :--- | :--- |
| 照片檔案 | exiftool 認得、且檔案裡有記錄快門次數的機型都能讀。**部分機型（尤其是較新的無反機身）檔案內本來就沒有次數**，程式會明確告知，而不是顯示失敗。 |
| USB 直連 | 只有 Canon 的 5D Mark IV 通訊格式用實機封包核對過（見測試）。其他機型、以及整條 USB 流程，**尚未經真機端到端驗證**。 |
| USB 風險 | 較新的 Canon 機身（DIGIC 6 以後）需走原廠的維修指令通道。**實測中，EOS 90D 在收到第一個指令後當機並顯示 Err 70，需拔電池才恢復。** 因此現在這條通道只對唯一核對過的 EOS 5D Mark IV 開放，其他 Canon 新機不會送出任何指令，請改用照片檔案。 |
| Sony 新機 | 部分新機身（如 A1 II）需要 exiftool 13.19 以上才讀得到次數，且有些機身的次數在檔案裡是加密的。若讀不到，請先更新 exiftool。 |
| 額定壽命 | 僅收錄有原廠公布數字的機型。Panasonic、OM System 等找不到可靠來源，暫未收錄。 |

## 安全設計

- **USB 只送出讀取指令**：所有送往相機的指令都經過同一個檢查入口，只放行讀取類的操作碼與 Canon 的三個唯讀工廠指令（`MonOpen`、`MonClose`、`MonReadAndGetData`），其餘一律拒絕，有測試涵蓋大小寫變化與後綴變化。Linux 版只呼叫 libgphoto2 的讀取介面，測試以語法樹確認沒有寫入、拍照或刪除類呼叫。
- **exiftool 當外部程式處理**：不經 shell，檔案路徑放在 `--` 之後；只執行檔名為 `exiftool`、非他人可寫、版本 12.38 以上的檔案，並執行解析捷徑後的實際檔案；輸出有大小與時間上限，逾時會強制終止；解析結果會清除控制字元並限制長度。
- **隱私**：紀錄只存在本機（Linux 為 `~/.local/share/camera-shutter-count/`，權限 0600）。程式本身不上傳任何資料；更新檢查（macOS 預設開啟、Linux 預設關閉）只會連到 GitHub。

## 安裝

### macOS（13 以上，Apple Silicon 與 Intel）

1. 執行 `./package_app.sh`，打開 `dist/` 裡的 `.dmg`，把 App 拖進「應用程式」。
2. App **沒有經過 Apple 公證**。如果第一次開啟被 macOS 擋下：
   - **macOS 15 以上**：先按「完成」，再到「系統設定 → 隱私權與安全性」最下方按「仍要打開」。
   - **macOS 13、14**：在 App 上按右鍵 →「打開」，再按一次「打開」。
3. 讀取照片檔案前安裝 exiftool：`brew install exiftool`（或到官網下載安裝包）。

### Linux（Debian / Ubuntu）

先用 `linux/packaging/build_deb.sh` 產生安裝檔，再執行：

```bash
sudo apt install ./camera-shutter-count_<version>_all.deb
```

`apt` 會一併安裝 exiftool（需 12.38 以上，因此 Ubuntu 20.04 不支援）。USB 模式需要 `python3-gphoto2`（建議套件）。詳見 [`linux/README.md`](linux/README.md)。

## 從原始碼建置

```bash
# macOS
swift test                 # 單元測試
./package_app.sh           # 通用版 .app，並在 dist/ 產生 zip 與 dmg

# Linux
cd linux
python3 -m unittest discover -s tests
packaging/build_deb.sh
```

模型資料庫以 `Sources/CameraShutterCore/Models.swift` 為唯一來源，`scripts/export_models_json.py` 會匯出給 Linux 版使用。介面圖示與品牌字標來自開放授權的 SVG 原檔（`Resources/IconSources`），以 `scripts/svg_to_swift.py` 與 `linux/tools/prepare_assets.py` 轉換。

## 發佈流程

1. 修改 `VERSION`，並在 `CHANGELOG.md` 加上帶日期的 `## x.y.z — YYYY-MM-DD` 區段（也是更新對話框的說明）。
2. 在 Linux 建 `.deb`，複製到 `dist/`。
3. `./package_app.sh && ./release.sh` 先做出簽章後的 `appcast.xml`（不發布任何東西）。
4. 確認無誤、已 push 到 `main` 後，`./release.sh --publish` 才會建立 tag 與 GitHub Release（macOS zip／dmg、Linux deb、appcast.xml）。

更新簽章金鑰：私鑰存在登入鑰匙圈（帳號 `camera-shutter-count`，由 Sparkle 的 `generate_keys` 產生），公鑰放在 `sparkle_public_key.txt`。沒有公鑰時，打包出的 App 會關閉更新功能。

## 授權與商標

專案採用 [MIT License](LICENSE)。第三方素材的來源與授權見 [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md)。

品牌名稱與標誌為各自所有者的商標，此處僅用於標示本工具可讀取的相機品牌；本專案與這些公司沒有隸屬或背書關係。exiftool 為 Phil Harvey 的獨立程式，未內建於本專案，只會呼叫使用者自行安裝的版本。
