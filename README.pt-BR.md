# Mac Manager

<details>
<summary>Português (Brasil) · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · **Português (Brasil)** · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [DMG · Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14+ · Swift 6 · [Versões](https://github.com/wenkesong-li/MacManager/releases) · [Guia em chinês](docs/USER_GUIDE.zh-CN.md)

Autor [文可颂](https://github.com/wenkesong-li) · [Repositórios do autor](https://github.com/wenkesong-li?tab=repositories) · [Repositório do projeto](https://github.com/wenkesong-li/MacManager)

Confira o espaço livre ou inicie um serviço pela barra de menus. Na janela principal, compare as versões instaladas e organize as compilações por projeto.

![Espaço livre e uso de CPU e memória](assets/locales/pt-BR.jpg)

## Primeiros passos

> Este pacote tem assinatura local e não foi notarizado pela Apple.

1. Este guia descreve o código da versão 3.0.0. Confira a versão, a arquitetura e as informações de assinatura antes de arrastar **Mac Manager.app** para **Aplicativos**.
2. Clique em [**M**](assets/menu_bar.png) para ver o estado do sistema e os atalhos favoritos. Dois cliques abrem a janela principal. O clique direito mostra o menu de ferramentas.
3. Reordene ou oculte ferramentas na biblioteca. Em Ajustes, escolha um dos três temas, personalize os atalhos e conceda apenas as permissões necessárias.

**Atualizar pelo app** · Se você instalou a versão 1.38.28 pelo DMG, acesse **Ajustes → Sobre e atualizações → Verifique se há atualizações**. O Mac Manager baixa apenas as alterações quando possível ou o pacote completo se necessário. A assinatura é verificada antes da instalação.

## Personalize seu espaço

- Abra a paleta do painel M para escolher o tema e a aparência clara, escura ou do sistema. O app segue a ordem de idiomas do Mac. Nos ajustes, você pode escolher entre 21 idiomas. Alguns detalhes continuam em inglês.
- Clique no disco para ver o uso do espaço ou em CPU e memória para ordenar os processos. O nome editado no início também aparece no painel M.
- O início sugere até três ferramentas abertas pelo menos três vezes em 14 dias. Clique com o botão direito para remover uma sugestão. Desativar as sugestões apaga as contagens locais e mantém os itens fixados.

<img src="assets/tray-theme.png" width="340" alt="Personalize seu espaço">

## Onde encontrar cada função

| Área | O que fazer |
| --- | --- |
| **Limpeza** | Examine caches, registros, Lixo e resultados da verificação de malware. Em Desempenho, confira processos e itens de início de sessão. |
| **Apps e privacidade** | Confira os apps e as extensões antes de remover, busque atualizações e consulte as permissões. |
| **Arquivos** | Encontre duplicatas e arquivos grandes, abra pastas lado a lado, compacte arquivos e adicione ações ao Finder. |
| **Ferramentas do dia a dia** | [Selecione uma área](assets/capture.png) para anotar, reconhecer texto, traduzir ou gravar. [Recorte ou gire imagens](assets/viewer.png) e pesquise no histórico da área de transferência. |
| **Manter ativo** | [Defina um temporizador](assets/awake.png). Para continuar com a tampa fechada, conecte o Mac à tomada e autorize o auxiliar. |

## Ambiente local de desenvolvimento

Abra **Developer → Environments → Quick scan**. Se faltar uma ferramenta, adicione a pasta de instalação. Confira a versão e o caminho do executável antes de iniciar o serviço.

![Serviços detectados com versão e estado](assets/environment.png)

- [Inicie ou reinicie](assets/service-start.png) instalações compatíveis de MySQL, Redis, Nginx, MinIO e Nacos. Ative a abertura do Mac Manager ao iniciar sessão antes de automatizar a de apps ou serviços independentes.
- Pare o serviço gerenciado antes de [alterar as portas](assets/service-ports.png). As opções de senha variam conforme o serviço. Após alterações, confira novamente o início automático.
- Compare as versões instaladas de JDK, Node.js e Python com as [publicadas](assets/versions.png) e instale as compatíveis. A troca da versão padrão só afeta novos terminais.
- Instale pacotes pelo Homebrew ou implante contêineres compatíveis de MySQL, PostgreSQL e Redis com o Docker local.
- Verifique a origem das Skills antes de atualizá-las em lote. Em [AI Cache & Builds](assets/ai-builds.png), confira no Finder as compilações antigas por projeto e versão antes de movê-las para o Lixo.

> Ao sair, o Mac Manager encerra os serviços independentes que iniciou diretamente. O Homebrew gerencia os próprios serviços. Interrompa as compilações e faça backup dos arquivos importantes antes de apagar em definitivo.

## Compilar a partir do código-fonte

Em um Mac com chip da Apple, use Git, Swift 6 e Python 3. Omita `--app-only` para criar um DMG. Atualizações assinadas exigem [configuração adicional](docs/IN_APP_UPDATES.md).

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

<details>
<summary>Verifique você mesmo a ausência de telemetria</summary>

A consulta de versões e a instalação de pacotes podem acessar os servidores dos fornecedores. Os comandos abaixo examinam o pacote instalado.

A verificação de atualizações, o download de Skills e a atualização opcional da base do MalwareBazaar podem usar a rede. Se um arquivo assinado corresponder a um registro da base, o macOS poderá consultar o serviço OCSP da Apple para verificar se o certificado de assinatura foi revogado. O Mac Manager verifica localmente se o MinIO e o Nacos estão prontos para uso.

Com o Mac Manager aberto, execute o comando abaixo no Terminal. Ele lista as conexões de rede abertas naquele momento pelos processos do pacote do app. Conexões já encerradas não aparecem na lista.

```bash
(
  app=$(cd "/Applications/Mac Manager.app" && pwd -P) || exit 1
  pids=$(ps -ww -axo pid=,comm= | awk -v root="$app/" '
    { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
      if (index($0, root) == 1) print pid }' | paste -sd, -)
  if [ -n "$pids" ]; then
    lsof -nP -a -p "$pids" -i
  fi
)
```

Na raiz do repositório, execute o comando a seguir para verificar as funções de rede e os endereços incorporados ao app instalado. A verificação inclui os componentes `Sparkle.framework`, `Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc`.

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

</details>

## Termos de uso

Os novos conteúdos originais do Mac Manager 3.0 destinam-se exclusivamente ao uso não comercial. O código de terceiros e o código preexistente mantêm suas licenças originais. [LICENSE](LICENSE) · [Privacidade e segurança](SECURITY.md)
