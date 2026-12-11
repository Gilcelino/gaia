# Gaia: assistente de voz offline para o Home Assistant

App Flutter para **Android, Windows e Linux**. Você diz **"Hey Gaia"**, depois o comando em português, e o app executa as ações no Home Assistant. Tudo roda na rede local, sem nuvem.

```
Microfone ──► Vosk (gramática "hey gaia")  ──detectou──►  Vosk português completo
                                                              │ texto
                                                              ▼
                       Analisador por regras (no aparelho, usa entidades/áreas do HA)
                          │ não entendeu? ──► Ollama (opcional) ──► Assist do HA (opcional)
                          ▼
               REST do Home Assistant  ──►  Zigbee2MQTT  ──►  dispositivos Zigbee
```

## Como funciona o "segundo plano" (estilo Ok Google)

1. A Gaia fica ouvindo com o app minimizado. No Android aparece uma notificação fixa "Gaia está ouvindo". No Windows/Linux, o X da janela só esconde o app, que continua com o ícone na bandeja.
2. Você diz **"Hey Gaia"** e a tela do assistente aparece **por cima de tudo**: anel neon animado, "Ouvindo..." e barras de voz.
3. Você fala o comando. A frase aparece na tela, a Gaia executa e **responde em texto e por voz** (ex.: "Liguei Luz do Teto.").
4. Depois de alguns segundos (ajustável em ⚙, padrão 3 s) a tela some e a Gaia volta a esperar o "Hey Gaia".

| Plataforma | Como a tela aparece |
|---|---|
| Android, app aberto | camada sobre a tela principal |
| Android, app minimizado | sobreposição sobre outros apps. Exige a permissão **"Aparecer sobre outros apps"**, que tem botão em ⚙ |
| Windows/Linux, janela na frente | camada sobre a tela principal |
| Windows/Linux, janela escondida ou minimizada | painel compacto, sem bordas e sempre no topo, que some depois |

No Android, libere também **"Sem restrição de bateria"** em ⚙. Sem isso, alguns aparelhos baratos matam o app em segundo plano.

## Nome, frases de ativação e sensibilidade (⚙ → Assistente)

- **Nome do assistente:** aparece na tela, na notificação e nas respostas (ex.: "José"). O botão *Usar o nome nas frases de ativação* gera `ei josé, olá josé, oi josé`.
- **Frases de ativação:** qualquer uma delas ativa o assistente. A tela de configurações verifica cada frase na hora contra o vocabulário do modelo, que tem ~99 mil palavras:
  - ✔ ok;
  - ⚠ palavra única: gera mais falsos alarmes;
  - ✖ palavra que o modelo não conhece: a frase será ignorada. Exemplo: **"hey"** não existe no modelo em português, então use **"ei"**, que soa igual. "alexa" e "jarvis" também não existem.
- **Sensibilidade 1–5:**

| Nível | Como detecta |
|---|---|
| 1 | reconhecimento livre, confiança ≥ 85% (só com a frase bem clara) |
| 2 | reconhecimento livre, confiança ≥ 65% |
| 3 (padrão) | gramática restrita às frases, confiança ≥ 80%, espera a frase terminar |
| 4 | gramática, confiança ≥ 55% |
| 5 | gramática, ativa no meio da fala (era o comportamento antigo: sensível demais) |

Nos níveis 1–4 dá para falar tudo de uma vez ("olá josé, acende a luz da sala"): o áudio da frase é reaproveitado para o comando.

O **nome do ícone** do app no celular ou no Windows não muda pelo app, porque é definido na instalação. Só muda o que aparece dentro dele.

## Por que roda em aparelho barato

| Parte | O que usa | Custo |
|---|---|---|
| Palavra de ativação | Vosk com gramática mínima | quase nada de CPU |
| Voz → texto | `vosk-model-small-pt-0.3` (~31 MB) | roda num celular/tablet de entrada ou num Raspberry Pi |
| Texto → comandos | regras + busca aproximada | milissegundos, sem GPU |
| Fallback 1 | Assist do próprio HA (entende pt) | já roda na sua VM do Proxmox |
| Fallback 2 (opcional) | Ollama, ex. `qwen2.5:3b` | só se você tiver um PC sobrando |

## Exemplos que funcionam (cobertos por `test/rule_parser_test.dart`)

- "hey gaia, ativa o cenário festa para a sala e desligue as lâmpadas da cozinha" → `scene.turn_on(scene.festa_sala)` + `light.turn_off(todas da cozinha)`
- "acenda a luz da sala e da cozinha": a segunda parte herda o verbo da primeira
- "desligue a luz do quarto feche a persiana e ligue o ventilador": três ações
- "coloque a luz do quarto em cinquenta por cento", "deixa o abajur azul", "diminui a luz da sala"
- "coloque o ar condicionado em vinte e dois graus"
- "apague todas as luzes"; "apague a luz" usa o cômodo configurado no aparelho
- tolera erros do reconhecimento, ex. "sinema" → cena Cinema

Fechaduras e alarmes **ficam de fora de propósito** (segurança).

## Instalação

1. Instale o [Flutter SDK](https://docs.flutter.dev/get-started/install). Para Android, instale também o Android Studio.
2. Na pasta do projeto, rode:
   - Windows: `powershell -ExecutionPolicy Bypass -File setup.ps1`
   - Linux: `bash setup.sh`

   O script gera as pastas das plataformas, baixa o modelo de voz para `assets/models/`, ajusta o Android (permissão de microfone, HTTP local, minSdk 24) e roda os testes.
3. Rode o app:
   - `flutter run -d windows` / `flutter run -d linux`
   - APK: `flutter build apk --release` → `build/app/outputs/flutter-apk/app-release.apk`
4. No app, abra ⚙ e informe:
   - **URL do HA**, ex. `http://192.168.0.50:8123`
   - **Token**: HA → seu Perfil → Segurança → *Tokens de acesso de longa duração*
   - **Cômodo deste aparelho** (opcional)

## Dicas para melhorar o reconhecimento

- Dê nomes e **áreas** claros no HA ("Lâmpada Cozinha 1" na área *Cozinha*; cena "Festa Sala"). O app lê as áreas automaticamente, incluindo a área herdada do dispositivo.
- Use **Apelidos** em ⚙ para nomes difíceis: `luz do sofá = light.sala_abajur`.
- Toque em 🔄 depois de criar entidades novas no HA.
- Use a caixa **"Testar comando digitado"** para testar frases sem falar.

## Notas de build

- `packages/vosk_flutter/` é uma cópia local do `vosk_flutter` 0.3.48 com o build Android atualizado (namespace, compileSdk 36, `http` 1.x, `permission_handler` 12). O original do pub.dev não compila com o Gradle atual.
- `NuGet.Config` na raiz força o nuget.org nos plugins Windows. Isso evita feeds privados da máquina que podem estar fora do ar.
- `android/gradle.properties` tem `kotlin.incremental=false`, porque o cache do pub e o projeto em discos diferentes quebram o Kotlin no Windows.
- `tools/nuget.exe`: os plugins `flutter_tts` e `permission_handler` precisam do `nuget.exe` no PATH para compilar no Windows. O `setup.ps1` baixa. Antes de `flutter build windows`, rode `$env:PATH = "$PWD\tools;$env:PATH"`.
- `window_manager` 0.7 e `tray_manager` 0.9 são usados pela API `legacy.dart`, que é estável. Os avisos de "deprecated" no `flutter analyze` são esperados.
- Linux: a bandeja precisa de `libayatana-appindicator3-dev`. A resposta falada não existe no Linux, que mostra só texto.
- APK menor por arquitetura: `flutter build apk --release --split-per-abi`. Use `armeabi-v7a` em celulares antigos e baratos e `arm64-v8a` nos atuais.

## Problemas comuns

- **Windows/Linux: erro ao carregar `libvosk`.** Baixe o pacote `vosk-win64`/`vosk-linux-x86_64` em <https://github.com/alphacep/vosk-api/releases> e copie `libvosk.dll`/`libvosk.so` para a pasta do executável (`build/windows/x64/runner/Release/` ou `build/linux/x64/release/bundle/lib/`).
- **Linux sem áudio:** o plugin `record` usa PulseAudio/PipeWire (`pulseaudio-utils`).
- **Android para de ouvir em segundo plano:** confira em ⚙ as permissões "Aparecer sobre outros apps" e "Sem restrição de bateria". A escuta roda num serviço próprio e continua mesmo com o app fechado. Alguns fabricantes (Xiaomi, Samsung, Motorola...) ainda matam serviços: libere a **inicialização automática** e marque o app como **sem restrição** nas configurações de bateria do aparelho. Para parar de vez, desligue "Funcionar em segundo plano" em ⚙.
- **A resposta não é falada:** instale a voz em português do sistema (Android: *Configurações → Idioma → Saída de texto para voz*; Windows: *Configurações → Hora e idioma → Fala → adicionar Português (Brasil)*).
- **"gaia" não é detectado:** ajuste as *variações* em ⚙ (ex. `guaia, gaya`).

## Estrutura

```
lib/
  main.dart                 entrada do app + entrada da sobreposição Android (overlayMain)
  gaia_core.dart            fluxo: voz → tela do assistente → executa → fala → some
  ui/home_page.dart         tela principal (design Designer/Aplicativo.png)
  ui/assistant_view.dart    tela "Ok Google" (design Designer/Segundo plano.png)
  ui/glow_ring.dart         anel neon com luzes suaves, ondas e barras de voz
  ui/gaia_theme.dart        cores e fundo
  assistant/assistant_state.dart  estado da tela do assistente
  platform/android_background.dart serviço em 1º plano + sobreposição (Android)
  platform/desktop_window.dart     bandeja + painel compacto (Windows/Linux)
  nlu/response_builder.dart frase de resposta ("Liguei Luz do Teto.")
  settings_page.dart        configurações
  config.dart               preferências salvas
  voice/voice_engine.dart   microfone + Vosk (ativação e comando)
  nlu/rule_parser.dart      interpretação em português (núcleo)
  nlu/text_utils.dart       normalização, números por extenso, similaridade
  nlu/llm_parser.dart       fallback Ollama (saída validada)
  nlu/command_processor.dart  encadeia regras → Ollama → Assist e executa
  ha/ha_client.dart         REST do Home Assistant
test/rule_parser_test.dart  testes do interpretador
```
