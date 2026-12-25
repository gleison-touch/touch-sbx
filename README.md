# touch-sbx

Docker Sandbox para desenvolvimento dos projetos da Touch.

Este repositório tem um kit (mixin) do [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (`sbx`) que prepara o sandbox com:

| O quê | Como fica no sandbox |
|---|---|
| Java 8 | Temurin `8u514-b01` em `/opt/java/jdk8` (`JAVA_HOME`) |
| Maven 3 | `3.10.2` em `/opt/maven` (`MAVEN_HOME`) |
| `~/.m2/settings.xml` | mirror `touch-nexus3` → `maven-public`, perfil `touch-default`, plugin group `br.com.touchtec.maven.plugins` |
| `~/.m2/repository` | [compartilhado entre todos os sandboxes](#cache-do-maven), separado do `~/.m2` da sua máquina |
| `~/.npmrc` | registry `npm-all` do Nexus, `ignore-scripts=true` |
| Chromium | para os testes do karma. Os pacotes vêm na imagem do kit, então não são baixados a cada sandbox. `CHROME_BIN` e `PUPPETEER_EXECUTABLE_PATH` apontam para ele, e o puppeteer não baixa outro |
| idd | skills e agents baixados da branch `alpha` do `touch-ai-tools` ao criar o sandbox |
| Rede | `nexus3.touchtec.com.br` só para leitura: só `GET` e `HEAD`, nas portas 443 e 5000. As portas 5001 e 5002 são bloqueadas |
| Senhas | ficam na sua máquina. O proxy do sandbox as coloca nas requisições, então nunca entram no sandbox |
| Docker | o sandbox tem o próprio Docker Engine. O login no registro `:5000` (pull) do Nexus é feito pelo proxy |

O Java do sandbox já confia no certificado do proxy do sbx: um passo de inicialização o importa no `cacerts` do JDK a cada boot.

O comando `touch-sbx` junta ao kit o que ele não consegue definir sozinho: os [MCPs da Touch](#mcps-da-touch) e as pastas montadas.

## Instalar

```bash
curl -fsSL https://github.com/gleison-touch/touch-sbx/releases/latest/download/install.sh | bash
```

O instalador põe os scripts em `~/.local/share/touch-sbx` e o comando `touch-sbx` em `~/.local/bin`, sem `sudo`. Ele não cria nenhum sandbox. Para criar o primeiro:

```bash
touch-sbx --novo
```

O comando pergunta o que configurar:

- a pasta do projeto, onde o Claude começa;
- outras pastas para montar, e se o agente pode alterá-las;
- se o agente pode [escrever no Jira e no Gerrit](#mcps-da-touch);
- o nome do sandbox;
- se o `sbx` pode usar kits de `ghcr.io/gleison-touch/`. Por padrão, ele só aceita os do Docker Hub;
- a sua senha do Nexus.

As duas últimas só aparecem na primeira vez. Para ver todas as opções, use `touch-sbx --help`.

Para atualizar, rode o `curl` de novo. Os sandboxes que já existem continuam na versão com que foram criados. Para instalar uma versão específica, use `| TOUCH_SBX_VERSAO=1.2.3 bash` no final, com o número de uma das [releases](https://github.com/gleison-touch/touch-sbx/releases).

### O que você precisa ter

- `sbx` instalado e logado (`sbx login`);
- `python3` no PATH;
- os MCPs da Touch instalados pelo `touchhealth-mcp-setup`;
- sua senha do Nexus em texto puro. A do `~/.m2/settings.xml` da sua máquina está criptografada e não serve;
- a VPN ligada.

Não há passo de configuração separado. Antes de criar um sandbox, o `touch-sbx` confere a sua máquina e faz só o que faltar:

| O quê | Como |
|---|---|
| MCPs de Jira, Gerrit e Confluence | Registra no `sbx`, no [modo escolhido](#mcps-da-touch). Refaz sozinho se os scripts mudarem de lugar |
| Senha do Gerrit | Usa a que o MCP do Gerrit já tem no keyring. O kit baixa o idd com ela |
| Senha do Nexus | Pede usuário e senha uma vez e guarda no keyring da sua máquina, como `touch-sbx-nexus`. Vale para Maven, npm e Docker |

Antes de criar cada sandbox, o script copia as senhas para o cofre do `sbx`, só para o nome dele: `touch-gerrit`, `touch-nexus` e o registro Docker `:5000`. Os sandboxes de outros projetos não as recebem. O `sbx rm` apaga as do sandbox removido. Para conferir, rode `sbx secret ls`.

As senhas são testadas antes de guardadas, e cada uma só pode ser usada no seu host (`~/.config/sbx/credentials.yaml`). Se algo falhar, o script diz o motivo e não cria o sandbox.

**Trocou a senha do Nexus ou do Gerrit?** Refaça a configuração. A senha nova vale para os próximos sandboxes. Os que já existem continuam com a antiga: remova-os com `sbx rm` e crie de novo.

```bash
touch-sbx --configurar
```

## Abrir um sandbox

```bash
touch-sbx ~/Workspace/meu-projeto
```

Sem a pasta, o script usa a atual. Na primeira vez, ele baixa o kit e cria o sandbox `touch-<pasta>` com o Claude, o que leva alguns minutos. Nas seguintes, só reconecta. Os outros sandboxes são criados em segundos, porque a imagem do kit só é baixada uma vez por versão. **Crie com a VPN ligada:** sem ela, o sandbox abre sem o idd. Se o Gerrit não responder, o script avisa e pergunta se deve criar mesmo assim.

Com a máquina configurada, o script guarda as senhas para o sandbox e executa o `sbx run`, com as opções certas:

```bash
sbx run claude --name touch-meu-projeto --kit ghcr.io/gleison-touch/touch-sbx:VERSAO --skills off \
  --static-mcp touchhealth-jira-mcp,touchhealth-gerrit-mcp,touchhealth-confluence-mcp \
  ~/Workspace/meu-projeto ~/.cache/touch-sbx/gerrit-mcp-files:ro ~/.cache/touch-sbx/jira-mcp-files:ro \
  ~/.cache/touch-sbx/m2-repository:/home/agent/.m2/repository ~/.cache/touch-sbx/jira-mcp-envio
```

| Parte | Por quê |
|---|---|
| `--kit` | A imagem do kit, na mesma versão dos scripts instalados |
| `--name` | Identifica o sandbox. Com o mesmo nome, o script reconecta em vez de criar outro |
| `--skills off` | Libera `~/.claude/skills`, onde o kit instala o idd. Por padrão, o `sbx` monta ali, só para leitura, a área compartilhada dele |
| `--static-mcp` | Só esses três MCPs. Sem isso, o agente acha e adiciona sozinho qualquer MCP registrado na sua máquina |
| `gerrit-mcp-files:ro` e `jira-mcp-files:ro` | Onde os MCPs do Gerrit e do Jira, que rodam na sua máquina, gravam os arquivos e anexos que o agente pede |
| `m2-repository` | O `~/.m2/repository` de todos os sandboxes |
| `jira-mcp-envio` | Onde o agente põe os arquivos que vai enviar ao Jira |

Com `--mcp-read-only`, os nomes dos MCPs ganham o sufixo `-ro`, e a pasta `jira-mcp-envio` não é montada.

### Cache do Maven

Todos os sandboxes usam o mesmo `~/.m2/repository`, que fica em `~/.cache/touch-sbx/m2-repository` na sua máquina. O que um baixa, os outros aproveitam, e a pasta continua lá quando um sandbox é removido. O `~/.m2` da sua máquina não é usado.

- O `mvn install` de um sandbox também aparece nos outros. Dois sandboxes que instalam a mesma versão SNAPSHOT sobrescrevem um ao outro: vale a última. Se isso atrapalhar, use `-Dmaven.repo.local=/home/agent/m2-isolado` em um deles.
- Os sandboxes deixam de ser isolados nesse ponto: um agente pode alterar um jar que outro vai usar. Não use essa pasta no Maven da sua máquina.
- Não há limite de tamanho. Para limpar, feche os sandboxes e apague o conteúdo da pasta.

### Mais de uma pasta

O Claude começa na primeira. As outras são montadas também:

```bash
touch-sbx ~/Workspace/meu-projeto ~/Workspace/outro-projeto ~/Workspace/documentacao:ro
```

- Cada pasta é montada no mesmo caminho da sua máquina. Para mudar o destino, use `PASTA:/caminho/no/sandbox`.
- `:ro` monta só para leitura. É útil para documentação e código de referência.
- **As pastas só podem ser definidas na criação.** Para incluir outra, remova o sandbox com `sbx rm` e crie de novo. O cache do Maven é mantido.
- Não monte com escrita `~/.local/share/touch-sbx`, nem um clone deste repositório que você use para abrir sandboxes: o agente poderia alterar os scripts de `scripts/mcp/`, que rodam na sua máquina.

### Rascunho (`--rm`)

Para um sandbox de uso único, removido quando você sai do Claude:

```bash
touch-sbx ~/Workspace/meu-projeto --rm
```

O nome ganha o sufixo `-rm`, para não tocar no sandbox normal do projeto. O que foi feito nas pastas montadas fica na sua máquina. O que só existe dentro do sandbox, como o plano do idd, é apagado: copie antes com `sbx cp`.

### Outros comandos

| Para | Comando |
|---|---|
| Usar outro nome | `touch-sbx ~/Workspace/meu-projeto --name touch-teste`. Para abrir de novo, basta `touch-sbx --name touch-teste` |
| Abrir um terminal no sandbox | `sbx exec -it touch-meu-projeto bash` |
| Impedir que o agente escreva no Jira e no Gerrit | `touch-sbx ~/Workspace/meu-projeto --mcp-read-only`, na criação. Veja [MCPs da Touch](#mcps-da-touch) |
| Remover | `sbx rm touch-meu-projeto` |

As demais opções do `sbx run`, como `--memory`, vão no final do comando.

## idd

O kit baixa as skills do `touch-ai-tools` ao criar o sandbox e instala o `idd`, as 11 skills de que ele depende e os agents `developer`, `implementador` e `planejador-fatias`.

- **Se não der para instalar:** o motivo aparece ao abrir o Claude, até você recriar o sandbox.
- **Versão nova:** recrie o sandbox. O download só acontece na criação.
- **Outra branch:** acrescente `--kit-arg touchToolsBranch=outra-branch` ao criar.
- **Skills locais:** para testar mudanças locais, monte a pasta delas ao criar. Ela tem prioridade sobre o download, e basta reiniciar o sandbox para atualizar:

  ```bash
  touch-sbx ~/Workspace/meu-projeto ~/Workspace/touch-ai-tools/packages/skills-catalog/skills:/opt/touch-skills:ro
  ```

O que muda em relação ao idd fora do sandbox:

- Com `--mcp-read-only`, o plano não é publicado no campo *Plano para Desenvolvimento*. Nos dois modos, o idd o mantém em `/home/agent/.touch-ai-tools-data/skill-data/idd/`. Para trazê-lo à sua máquina:

  ```bash
  sbx cp touch-meu-projeto:/home/agent/.touch-ai-tools-data/skill-data/idd/ .
  ```

- Os commits são locais, no repositório montado, com o nome e o e-mail do git da sua máquina. Não há push para o Gerrit.
- As métricas do `touch-ai-tools-cli` não são registradas.
- A busca de issues semelhantes (THIA) não existe no sandbox. Ela já vem desligada por padrão.

O kit faz dois ajustes na cópia: os nomes `mcp__touchhealth-<x>-mcp__*` viram `mcp__mcp-gateway__*`, porque o `sbx` junta todos os MCPs num servidor só, e cada pasta montada ganha um link em `~/workspace/<pasta>`, onde o idd procura os projetos.

## MCPs da Touch

Por padrão, o agente tem **todas as tools** dos MCPs de Jira, Gerrit e Confluence, inclusive as que escrevem. O que ele fizer sai com o seu usuário. Para liberar só a leitura, responda `n` à pergunta do `touch-sbx --novo` ou crie o sandbox com `--mcp-read-only`:

```bash
touch-sbx ~/Workspace/meu-projeto --mcp-read-only
```

| | Padrão | `--mcp-read-only` |
|---|---|---|
| Jira | Tudo | Ficam de fora `set_custom_field`, comentários, worklogs, transições e envio de anexos |
| Gerrit | Tudo | Ficam de fora comentários, respostas e resoluções, inclusive rascunhos |
| Confluence | Tudo (hoje, só há tools de leitura) | Só as tools de leitura conhecidas |

- **O modo só se define na criação.** Para trocar, remova o sandbox com `sbx rm` e crie de novo. Num sandbox que já existe com escrita, `--mcp-read-only` dá erro.
- **Só leitura:** cada script fixa as tools permitidas, e o servidor recusa as demais. O agente não alcança essa lista, porque ela vive no processo que roda na sua máquina.
- **Senhas:** os MCPs rodam na sua máquina, pelos scripts de `scripts/mcp/`, e leem a senha do keyring. O sandbox fala só com o gateway do `sbx`.
- **Outros sandboxes:** os MCPs ficam registrados na sua máquina. Um sandbox criado sem o `touch-sbx` e sem `--static-mcp` pode achá-los e usá-los, inclusive os com escrita.
- **Envio de arquivos ao Jira:** o `upload_attachment` e o `set_custom_field` (com `source_path`) leem o arquivo na sua máquina, fora do sandbox. Para o agente não enviar um arquivo qualquer dela, como uma chave SSH, um filtro (`scripts/mcp/_filtro-arquivos.py`) só aceita os que estão em `~/.cache/touch-sbx/jira-mcp-envio`, montada no sandbox. Se o agente pedir outro caminho, a resposta o orienta a copiar o arquivo para lá.
- **Arquivos do Gerrit:** o `read_file` grava o arquivo na sua máquina e devolve só o caminho. Por isso a pasta é montada no sandbox. Ela precisa ser `0700`, senão o MCP recusa a gravação.
- **Anexos do Jira:** o `download_attachment` também grava na sua máquina, em `~/.cache/touch-sbx/jira-mcp-files`, montada só para leitura. O MCP aceitaria outra pasta, pedida pelo agente, mas o mesmo filtro descarta esse pedido.
- **Limpeza:** os arquivos do Jira, baixados ou para envio, são temporários. Cada vez que o MCP do Jira inicia, ele apaga os de mais de um dia. Se o agente precisar de um deles de novo, basta baixar outra vez. Os arquivos do Gerrit não são apagados. As pastas do Gerrit e dos anexos ficam visíveis em todos os sandboxes, e a de envio, em todos os que têm escrita.
- **Conectores do claude.ai:** não passam pelo `sbx`. Os que estiverem ligados na sua conta também aparecem no sandbox, inclusive com escrita.

## Desenvolver o kit

Num clone deste repositório, o `scripts/touch-sbx.sh` faz o mesmo que o `touch-sbx`, mas constrói o kit local em vez de baixar o publicado. Assim você testa uma mudança antes de publicá-la:

```bash
scripts/touch-sbx.sh ~/Workspace/meu-projeto
```

O build roda no builder do próprio `sbx`, porque o script define `SBX_KIT_BUILDER=sandbox`. O Docker da sua máquina não precisa estar ligado.

Os MCPs ficam registrados com o caminho dos scripts. Ao alternar entre o clone e a instalação, o script os registra de novo na próxima criação.

### Trocar as versões do Java e do Maven

Na imagem publicada elas são fixas. Com o kit local, são argumentos:

```bash
scripts/touch-sbx.sh ~/Workspace/meu-projeto \
  --kit-arg jdkRelease=jdk8u522-b01 --kit-arg mavenVersion=3.9.11
```

O argumento `jdkRelease` é a tag de release em [temurin8-binaries](https://github.com/adoptium/temurin8-binaries/releases). Os argumentos só valem na criação do sandbox. Para aplicá-los, remova o sandbox com `sbx rm` e crie de novo. O cache do Maven é mantido.

### Atualizar o Chromium

O Chromium da imagem é o mais novo na data da publicação. Para atualizá-lo, publique uma versão. Com o kit local, o build fica em cache: para baixar de novo, remova o builder com `sbx kit builder rm`.

A imagem do `sbx` também muda com o tempo. Quando algum pacote do kit deixa de servir, a criação baixa só os que faltam. Se ela voltar a demorar, veja `/var/log/sbx-kits/touch-sbx/install-1.log` no sandbox e publique uma versão.

### Publicar uma versão

1. Envie os commits para a `main`. Não mude a versão nem crie a tag.
2. No GitHub, abra [Actions → Publicar](https://github.com/gleison-touch/touch-sbx/actions/workflows/publicar.yml), clique em *Run workflow* e escolha o que muda na versão: `minor`, `patch` ou `major`.
3. Depois, atualize o seu clone com `git pull`, porque o workflow cria um commit na `main`.

O workflow (`.github/workflows/publicar.yml`) calcula a versão a partir da última tag e a grava em `kit/touch-sbx/touch-sbx.yaml`, o único arquivo que tem o número. Depois publica a imagem no GHCR, para Intel e ARM, envia o commit e a tag e cria a release com o `install.sh` e os scripts. As notas da release são as mensagens dos commits desde a versão anterior, então escreva-as pensando em quem vai ler.

## Diferenças em relação ao `settings.xml` do host

- `skipTests` não fica ligado por padrão. O agente precisa rodar os testes.
- `git.username` não é definido. Se algum build precisar dele, passe `-Dgit.username=...`.
- Não há `<servers>`. A autenticação no Nexus é feita pelo proxy do sandbox.
- Há um `<proxies>` apontando para o proxy do sandbox (`gateway.docker.internal:3128`). O transporte HTTP do Maven 3.9+ ignora o proxy definido no `JAVA_TOOL_OPTIONS`. Sem esse bloco, o Maven sai direto, a credencial não é injetada e o Nexus responde 401. Se o projeto usar um `settings.xml` próprio (`mvn -s`), ele precisa desse mesmo bloco.

O `settings.xml` e o `.npmrc` só são criados quando não existem (`overwrite: false`). Uma mudança neles no kit só chega a um sandbox novo.

## Rede

### Nexus somente leitura

O proxy injeta a credencial do Nexus em **toda** requisição a `nexus3.touchtec.com.br`, em qualquer porta, inclusive nas de push. A injeção do `sbx` é por domínio e não tem campo de porta. Por isso o kit não depende só das permissões da conta no Nexus. Ele restringe a escrita na rede (`network-policy@2`):

- só `GET` e `HEAD` passam. `PUT`, `POST`, `DELETE` e os demais são recusados pelo proxy, então não há `mvn deploy`, `npm publish` nem upload pela API REST;
- as portas `5001` e `5002` são negadas. Sem conexão, a credencial não chega a elas, e não há `docker push`.

Maven, `npm install` e `docker pull` usam só `GET` e `HEAD`. O `npm audit` usa `POST` e falha no sandbox.

Na porta 443, um método fora de `GET` e `HEAD` não recebe um deny seco: o proxy responde `403` com `Approval required for nexus3.touchtec.com.br:443` e cria um pedido de aprovação na sua máquina. A requisição fica bloqueada, mas se você aprovar o pedido a escrita passa. Recuse sempre. Para o proxy recusar direto, sem pedido, crie o deny na sua máquina:

```bash
sbx policy deny network nexus3.touchtec.com.br --method POST,PUT,PATCH,DELETE
```

A porta 5000 (`POST`), a 5001 e a 5002 já são recusadas direto (`Blocked by HTTP policy` e `Blocked by local rule`), sem pedido.

Use, ao informar a senha do Nexus, uma conta que também seja só de leitura no Nexus. As duas proteções se somam.

### Gerrit

O kit só libera `git.touchtec.com.br` durante a criação do sandbox, só com `GET` e só para baixar arquivos do `touch-ai-tools`. Depois, o endereço é bloqueado e a senha deixa de ser enviada. Se o agente tentar acessá-lo, o `sbx` cria um pedido de aprovação na sua máquina: recuse. Mesmo aprovado, o acesso seria sem a senha. `jira`, `codesearch` e `confluence.touchtec.com.br` ficam sempre bloqueados: o caminho até eles são os MCPs.

### Chaves SSH da sua máquina

Por padrão, o `sbx` deixa todo sandbox usar as chaves carregadas no agente SSH da sua máquina (`ssh-add`). A chave não sai dela, mas o agente pode usá-la para login, por exemplo num push para o GitHub pela porta 443. Este projeto não precisa disso. Para desligar em todos os sandboxes:

```bash
sbx settings set ssh.agentForwardingEnabled false
```

A mudança só vale depois de reiniciar o serviço do `sbx`, o que pode interromper os sandboxes abertos:

```bash
sbx daemon restart
```

O `touch-sbx` avisa enquanto as chaves estiverem liberadas, mas não muda a opção, porque ela afeta também os sandboxes de outros projetos.

### Outros hosts

O padrão do `sbx` já libera Maven Central, npmjs, GitHub, Debian e `nodejs.org`. O `nodejs.org` é usado pelo `frontend-maven-plugin` para baixar o Node. Para ver o que foi bloqueado:

```bash
sbx policy log
```

Para liberar outro host:

```bash
sbx policy allow network outro.host.com.br
```

Um host que nenhuma regra libera ou nega fica bloqueado e gera um pedido de aprovação na sua máquina (`sbx policy approval ls`). Não há como descartar esses pedidos automaticamente. Para um host que você nunca vai liberar, crie uma regra de deny. Com ela, o acesso é recusado direto e não gera pedido:

```bash
sbx policy deny network host-indesejado.com
```

## Problemas comuns

| Sintoma | Causa provável |
|---|---|
| `HTTP Status: 401` no Maven ou npm | Credencial ausente ou errada. Rode `touch-sbx --configurar` e recrie o sandbox |
| `401` só no Maven, e `sbx policy log` mostra o Nexus como `transparent` | O `settings.xml` em uso não tem o bloco `<proxies>` |
| `403` do proxy no Nexus em `npm audit`, `mvn deploy`, `npm publish` ou `docker push` | Esperado: o sandbox só lê do Nexus. O corpo pode ser `Blocked by...` ou `Approval required...`; neste caso recuse o pedido na sua máquina (`sbx policy approval ls`). Veja [Nexus somente leitura](#nexus-somente-leitura) |
| `mvn dependency:get -Dartifact=...` avulso falha com `Remote host terminated the handshake` | Esse comando, fora de um projeto, resolve o artefato sem passar pelo proxy. Use `mvn dependency:resolve` num `pom.xml` |
| `401` cacheado (`(absent)` na mensagem) depois de corrigir a credencial | Rode o Maven com `-U` |
| `no binding authorizes touch-nexus` ao criar | Falta a entrada `touch-nexus` em `~/.config/sbx/credentials.yaml`. O `touch-sbx` cria essa entrada ao criar um sandbox |
| `read_file` do Gerrit falha com `Raiz de gravação está acessível a outros usuários` | A pasta `~/.cache/touch-sbx/gerrit-mcp-files` não é `0700`. Rode `chmod 700` nela |
| `kit ... cannot be installed — its source is not in your allowlist` | O `ghcr.io/gleison-touch/` não está liberado no `sbx`. O `touch-sbx` pede para liberar ao criar um sandbox |
| `401` ou `denied` ao baixar o kit do `ghcr.io` | O pacote no GitHub ainda está privado |
| O agente não abre as imagens da issue | O sandbox foi criado antes da montagem da pasta de anexos do Jira. Recrie-o |
| O agente não acha as tools que escrevem no Jira ou no Gerrit | O sandbox é somente leitura: foi criado com `--mcp-read-only`. Recrie-o sem a opção |
| `'source_path' recusado` ao enviar um arquivo ao Jira | Esperado: o MCP só lê de `~/.cache/touch-sbx/jira-mcp-envio`. O agente deve copiar o arquivo para lá |
| `read_file` do Gerrit grava, mas o agente não acha o arquivo | O sandbox foi criado antes da montagem da pasta do Gerrit. Recrie-o |
| `/idd` não aparece no sandbox | O motivo aparece ao abrir o Claude. Nos sandboxes criados antes desse aviso, veja dentro do sandbox: `grep -rh idd /var/log/sbx-kits/ /var/log/sbx-kit-startup.log`. Em geral é a VPN desligada na criação ou a senha do Gerrit trocada. Ligue a VPN ou rode `touch-sbx --configurar`, e recrie o sandbox |
| Tools do Jira ou do Gerrit respondem erro de autenticação | Os wrappers de `~/.local/bin` não leem a senha do keyring. Teste na sua máquina com `scripts/mcp/jira.sh` |
| Karma não acha o Chrome, ou o puppeteer tenta baixar um | O sandbox foi criado antes de o kit ter o Chromium. Recrie-o |
| Um teste do karma falha só com o Chromium do sandbox | Ele é mais novo que o do puppeteer do projeto. Confira o teste com um Chrome atual fora do sandbox |
| `PKIX path building failed` | O CA do proxy não está no `cacerts`. Veja `/var/log/sbx-kit-startup.log` no sandbox |
| Build do kit falha ao criar, com `unknown shorthand flag: 'f'` ou `failed to connect to the docker API` | Faltou `SBX_KIT_BUILDER=sandbox`, e o `sbx` tentou usar o Docker do host |

Logs do kit dentro do sandbox: `/var/log/sbx-kits/touch-sbx/` (instalação) e `/var/log/sbx-kit-startup.log` (boot).
