<p align="center"><img src="assets/app_icon.png" width="96" alt="Mac Manager"></p>
<h1 align="center">Mac Manager</h1>

[简体中文](README.md) · [English](README.en.md) · [Baixar](https://github.com/wenkesong-li/MacManager/releases/latest) · [Licença](LICENSE)

Com o Mac Manager, você acompanha o uso dos recursos do Mac pela barra de menus. Na janela principal, pode liberar espaço em disco, capturar a tela e iniciar serviços locais de desenvolvimento.

![Tela inicial do Mac Manager com indicadores do sistema e ações rápidas](assets/demo.png)

*As imagens mostram a interface em chinês com dados de exemplo.*

## Instalação

1. Baixe o arquivo DMG na [página de versões do GitHub](https://github.com/wenkesong-li/MacManager/releases/latest). A versão publicada, 1.38.22, requer um Mac com chip da Apple e macOS 14 ou posterior.
2. Abra a imagem de disco e arraste o **Mac Manager** para a pasta **Aplicativos**. O app foi assinado localmente e não passou pela notarização da Apple. O macOS pode exibir um aviso na primeira abertura.
3. Conceda as permissões conforme for usar cada recurso. Para gravar um vídeo da tela, por exemplo, autorize a gravação de tela.

## O ícone M na barra de menus

- **Clique uma vez** para ver o uso da CPU e da memória, o espaço livre em disco e o tamanho do Lixo. No modo de edição, escolha as ações rápidas e arraste os ícones para mudar a ordem.
- **Clique duas vezes** para abrir a janela principal.
- **Clique com o botão direito** para ver a lista de ferramentas.

Para capturar a tela, selecione uma área. A opção padrão é uma imagem. Para gravar um vídeo, mude para a gravação de tela e aguarde a contagem regressiva. Você pode visualizar e apagar os arquivos salvos na [área de capturas e gravações](assets/capture.png).

## Serviços locais

Nas ferramentas de desenvolvimento, abra o gerenciador de ambientes e inicie a busca rápida. Se houver várias instalações de um serviço, confira a versão, o caminho e o estado de cada uma antes de escolher qual iniciar.

![Serviços detectados pelo gerenciador de ambientes, com versão e estado](assets/environment.png)

O **código-fonte da versão 1.38.23** acrescenta a inicialização direta do MinIO e do Nacos 3.3.1 ao suporte existente para MySQL, Redis e Nginx. O DMG da versão 1.38.22 ainda não permite iniciar esses dois serviços diretamente.

- O Mac Manager procura instalações compatíveis em `~/Developer/Tools` e `~/Documents/development tools`. O MinIO usa `minio/config/minio.env`. O Nacos usa o Oracle JDK 17 e o arquivo `nacos/conf/application.properties`.
- Para iniciar os serviços ao entrar no macOS, ative a abertura automática do Mac Manager e depois a inicialização automática de cada serviço desejado. Se um serviço não iniciar, verifique se a porta já está em uso.
- É possível parar e reiniciar as instâncias iniciadas diretamente pelo app. Essas instâncias param quando você encerra o Mac Manager. Para controlar uma instância iniciada por outro programa, use o programa de origem.

Em [cache de IA e compilações](assets/ai-builds.png), revise os instaladores antigos e mova os que quiser para o Lixo. A versão mais recente de cada grupo é preservada. Confira o conteúdo antes de esvaziar o Lixo. No gerenciador de Skills, você pode verificar se há atualizações para todas as Skills instaladas e atualizar as selecionadas de uma só vez.

## Compilação a partir do código-fonte

Para compilar a versão 1.38.23 em um Mac com chip da Apple, instale as ferramentas do Swift 6, o Python 3 e o Git. Os comandos abaixo abrem o app diretamente na pasta do projeto e mantêm intacta a versão instalada.

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

## Verifique você mesmo a ausência de telemetria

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

[Privacidade e segurança](SECURITY.md) · [BSD-3-Clause](LICENSE)
