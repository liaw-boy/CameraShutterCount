<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Camera Shutter Count 圖示">
</p>

<h1 align="center">Camera Shutter Count</h1>

<p align="center">
  從照片檔案讀出相機的快門次數，並和同機型的額定壽命比較。<br>
  macOS（SwiftUI）與 Linux（GTK4）兩個版本。
</p>

<p align="center">
  <a href="#安裝">安裝</a> ·
  <a href="#功能">功能</a> ·
  <a href="#能讀到什麼不能讀到什麼">能讀到什麼</a> ·
  <a href="#更新與回到舊版">更新與回到舊版</a> ·
  <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="docs/images/report.png" alt="macOS 版的「快門檢測」頁：讀取一張 CR2 照片後，顯示機型、快門次數、額定壽命與耗損比例" width="645">
</p>

<p align="center">畫面中的相機序號、檔名與次數都是虛構的範例。</p>

> **尚未發佈正式版本。** 目前沒有可下載的安裝檔，請先[從原始碼建置](#從原始碼建置)。

## 需求

| | macOS 版 | Linux 版 |
|---|---|---|
| 系統 | macOS 13 以上，Apple 晶片或 Intel | Debian / Ubuntu（Ubuntu 20.04 不支援） |
| 讀照片檔案 | exiftool 12.38 以上，自行安裝 | exiftool 12.38 以上，`apt` 會一併安裝 |
| 建置 | Swift 5.9 以上 | Python 3 |

## 安裝

### macOS（13 以上，Apple Silicon 與 Intel）

1. 下載原始碼並執行 `./package_app.sh`（[建置說明](#從原始碼建置)），打開 `dist/` 裡的 `.dmg`，把 App 拖進「應用程式」。
2. App **沒有經過 Apple 公證**。如果 `.dmg` 是從別台電腦傳來的，第一次開啟可能被擋下：macOS 15 以上到「系統設定 → 隱私權與安全性」按「仍要打開」；macOS 13、14 在 App 上按右鍵 →「打開」。
3. 讀取照片檔案前安裝 exiftool：`brew install exiftool`（或到官網下載安裝包）。

### Linux（Debian / Ubuntu）

在專案根目錄執行 `linux/packaging/build_deb.sh`，安裝檔會放在 `dist/`，再執行：

```bash
sudo apt install ./dist/camera-shutter-count_<version>_all.deb
```

`apt` 會一併安裝 exiftool（需 12.38 以上，因此 Ubuntu 20.04 不支援）。USB 模式需要 `python3-gphoto2`（建議套件）。詳見 [`linux/README.md`](linux/README.md)。

## 功能

- **照片檔案檢測**：拖曳或選取 CR3、CR2、NEF、ARW、RAF、DNG、JPG，讀出快門次數、機身型號與序號。需另外安裝 [exiftool](https://exiftool.org)（12.38 以上）；未安裝時程式會在畫面上引導安裝。
- **USB 直連（實驗性）**：
  - macOS：透過 ImageCaptureCore，Canon（標準屬性與 MPU 通道）與 Nikon。
  - Linux：透過 libgphoto2，僅在相機機型提供快門計數項目時可用。
  - 許多較新的機身不會經由 USB 回傳快門次數，這些請改用照片檔案。
- **型號壽命庫**：Canon、Nikon、Sony、Fujifilm、Pentax、Ricoh 共 64 款機型的額定壽命，依公開資料整理（來源沒有逐筆記錄，僅供參考）。**資料庫外的機型只顯示次數，不計算耗損比例**，不會用猜的數字。
- **檢測紀錄**：搜尋、依來源篩選、單筆刪除、CSV／JSON 匯出、同一機身的次數變化圖（最多保留 500 筆）。
- **更新**：macOS 版以 Sparkle 每日檢查，並在你同意後才安裝；**自己建置的 App 沒有更新公鑰，更新功能是關閉的，不會連網**。Linux 預設不連網，在設定檔開啟後才會於啟動時查詢 GitHub 最新版並提示，不會自動下載安裝。

## 能讀到什麼，不能讀到什麼

| 項目 | 說明 |
| :--- | :--- |
| 照片檔案 | exiftool 認得、且檔案裡有記錄快門次數的機型都能讀。**部分機型（尤其是較新的無反機身）檔案內本來就沒有次數**，程式會明確告知，而不是顯示失敗。 |
| USB 直連 | 只有 Canon 的 5D Mark IV 通訊格式用實機封包核對過（見測試）。其他機型、以及整條 USB 流程，**尚未經真機端到端驗證**。 |
| USB 風險 | 較新的 Canon 機身（DIGIC 6 以後）需走原廠的維修指令通道。**實測中，EOS 90D 在收到這條通道的第一個指令（`MonOpen`）後當機並顯示 Err 70，需拔電池才恢復。** 因此現在這條通道只對唯一核對過的 EOS 5D Mark IV 開放。不過在 macOS 版按下「讀取快門」時，**任何** Canon 機身都會先收到一個標準的讀取指令（屬性 `0xD1AC`）；除了 5D Mark IV，讀不到就停止，不會再送工廠通道的指令。**較新的機身請直接用照片檔案，不要接 USB 讀取。** |
| Sony 新機 | 部分新機身（如 A1 II）需要 exiftool 13.19 以上才讀得到次數，且有些機身的次數在檔案裡是加密的。若讀不到，請先更新 exiftool。 |
| 額定壽命 | 依公開資料整理，程式裡沒有記錄每個數字的來源，不保證等於原廠公布值。Nikon Z8、Z9 與 Sony α9 III 只有電子快門，沒有機械快門可磨損，耗損比例對它們沒有實際意義。Panasonic、OM System 等找不到可靠來源，暫未收錄。 |

## 更新與回到舊版

- 還沒有正式版本，所以更新就是重新建置：`git pull` 之後再執行一次 `./package_app.sh`（Linux 為 `linux/packaging/build_deb.sh`）。
- 每一版的改動寫在 [CHANGELOG.md](CHANGELOG.md)，每一次修改都在 [commit 紀錄](https://github.com/liaw-boy/CameraShutterCount/commits/main)。
- 要回到之前的狀態，用 `git log --oneline` 找到想要的那一筆，執行 `git checkout 編號` 後重新建置；`git checkout main` 回到最新。
- 換版本前，可以先在「檢測紀錄」匯出 CSV 或 JSON 留底。

## 安全設計

- **USB 只送出讀取指令**：所有送往相機的指令都經過同一個檢查入口，只放行讀取類的操作碼與 Canon 的三個唯讀工廠指令（`MonOpen`、`MonClose`、`MonReadAndGetData`），其餘一律拒絕，有測試涵蓋大小寫變化與後綴變化。Linux 版只呼叫 libgphoto2 的讀取介面，測試以語法樹確認沒有寫入、拍照或刪除類呼叫。
- **exiftool 當外部程式處理**：不經 shell，檔案路徑放在 `--` 之後；只執行檔名為 `exiftool`、非他人可寫、版本 12.38 以上的檔案，並執行解析捷徑後的實際檔案；輸出有大小與時間上限，逾時會強制終止；解析結果會清除控制字元並限制長度。
- **隱私**：紀錄只存在本機（Linux 為 `~/.local/share/camera-shutter-count/`，權限 0600）。程式本身不上傳任何資料；更新檢查只會連到 GitHub：Linux 預設關閉；macOS 只有打包時附上更新公鑰的版本才會檢查，自己建置的不會。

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
