# Perfish

En liten prestandamätare för menyraden i macOS. Visar CPU, GPU, minne, nätverk och disk med grafer, plus en lista över de processer som drar mest.

Kräver macOS 14 (Sonoma) eller senare och Xcode Command Line Tools (installern hjälper till om de saknas).

## Installera

```bash
git clone https://github.com/dxmone/Perfish.git
cd Perfish
./install.sh
```

Installern bygger appen från källkoden, lägger den i `/Applications` (eller `~/Applications` om du inte får skriva i `/Applications`) och startar den. Kör samma kommando igen för att uppdatera efter en `git pull`.

Har du [GitHub CLI](https://cli.github.com) inloggat kan du också köra `install.sh` fristående: ligger skriptet utanför repot klonar det källkoden själv.

## Avinstallera

```bash
./install.sh --uninstall
```

Tar bort appen och dess inställningar.

## Bygga själv

```bash
./build.sh            # bygger build/Perfish.app
./build.sh --install  # bygger och kopierar till /Applications
```
