# Lab 1.1 · Site estático privado no Amazon S3 com CloudFront e OAC

![Amazon S3](https://img.shields.io/badge/Amazon%20S3-569A31?style=for-the-badge)
![Amazon CloudFront](https://img.shields.io/badge/Amazon%20CloudFront-8C4FFF?style=for-the-badge)
![IAM e Segurança](https://img.shields.io/badge/IAM%20%2F%20Security-DD344C?style=for-the-badge)
![SAA-C03](https://img.shields.io/badge/AWS-SAA--C03-FF9900?style=for-the-badge)

Laboratório prático de preparação para a certificação **AWS Certified Solutions Architect – Associate (SAA-C03)**.

## Cenário e objetivo

A **Clínica Patas**, uma clínica veterinária, precisa de publicar um site estático com:

| Requisito | Solução |
|---|---|
| Baixa latência global | Cache nas *edge locations* do CloudFront |
| HTTPS obrigatório | *Viewer protocol policy*: **Redirect HTTP to HTTPS** |
| Serverless e custo quase nulo | S3 + CloudFront, sem servidores |
| Bucket 100% privado | *Block Public Access* + **Origin Access Control (OAC)** |

**Região do bucket:** `eu-north-1` (Estocolmo).

## Arquitetura

```mermaid
flowchart LR
    U([Utilizador]) -->|HTTPS| CF[Amazon CloudFront<br/>Edge Locations / Cache]
    CF -->|Cache Miss: pedido assinado SigV4| OAC{{Origin Access Control}}
    OAC -->|s3:GetObject| S3[(Bucket S3 privado<br/>eu-north-1)]
    U -. acesso direto: 403 .-x S3
```

A *bucket policy* só permite a leitura ao serviço `cloudfront.amazonaws.com`, e apenas quando o pedido vem **desta** distribuição (`AWS:SourceArn`).

## Estrutura do repositório

```text
.
├── site/
│   ├── index.html
│   └── erro.html
├── policies/
│   └── s3-bucket-policy-oac.json   # exemplo sanitizado
├── images/                         # screenshots do laboratório
├── atualizar-imagens.ps1           # insere os screenshots no README
└── README.md
```

## Passo a passo

> Comandos para o **AWS CloudShell** (bash). Os nomes de bucket são globais: para repetir o laboratório, escolha outro nome.

```bash
BUCKET="lab11-site-patas2026"
REGION="eu-north-1"
```

### 1. Criar o bucket S3 privado

Fora de `us-east-1`, é obrigatório indicar o `LocationConstraint`.

```bash
aws s3api create-bucket --bucket $BUCKET --region $REGION \
  --create-bucket-configuration LocationConstraint=$REGION

# Os buckets novos já vêm assim; o comando torna a intenção explícita
aws s3api put-public-access-block --bucket $BUCKET \
  --public-access-block-configuration "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
```

![Block Public Access com as quatro opções ativas](images/01-s3-bucket-criado.png)

![Bucket na região eu-north-1](images/image.png)

### 2. Carregar o site

```bash
aws s3 sync ./site "s3://$BUCKET" --cache-control "max-age=300"
```

`max-age=300` indica ao CloudFront e ao browser que podem guardar cada ficheiro durante 5 minutos.

![index.html e erro.html no bucket](images/image (5).png)

### 3. Criar a distribuição CloudFront com OAC

Na consola do CloudFront, **Create distribution**:

1. **Origin:** o bucket S3, através do *endpoint* REST (`BUCKET.s3.eu-north-1.amazonaws.com`) e **não** do *website endpoint*.
2. **Origin access:** *Origin access control*, com assinatura de todos os pedidos (*Sign requests*).
3. **Viewer protocol policy:** *Redirect HTTP to HTTPS*.
4. **Cache policy:** *CachingOptimized*.
5. Confirmar a *bucket policy* no S3. Se a consola não a aplicar automaticamente, copiá-la para **Permissions → Bucket policy**.

A consola atual pede também a escolha de um plano de preços (*flat-rate* ou *pay-as-you-go*). Essa escolha afeta a [limpeza](#limpeza-de-recursos-cleanup).

Para consultar a política aplicada:

```bash
aws s3api get-bucket-policy --bucket $BUCKET --query Policy --output text | jq .
```

Exemplo sanitizado da política: [`policies/s3-bucket-policy-oac.json`](policies/s3-bucket-policy-oac.json).

![Bucket policy que autoriza apenas a distribuição](images/02-cloudfront-origem-oac.png)

### 4. Definir o *Default root object*

Em **General → Settings → Edit**: `Default root object = index.html` (sem `/` inicial).

![Default root object definido como index.html](images/image (8).png)

### 5. Configurar páginas de erro personalizadas

Em **Error pages → Create custom error response**:

| Erro da origem | Página de resposta | Código devolvido |
|---|---|---|
| 403 | `/erro.html` | 404 |
| 404 | `/erro.html` | 404 |

*Error caching minimum TTL*: 10 segundos.

Não se trata de um redirecionamento HTTP: o CloudFront devolve o conteúdo de `erro.html` no URL pedido.

![Criação da resposta de erro 403](images/03-cloudfront-error-page.png)

![Resposta 403 criada](images/03-cloudfront-error-pages.png)

![Respostas 403 e 404 configuradas](images/04-site-https-versao1.png)

Depois de a distribuição terminar o *deploy*, o site fica disponível em `https://<distribuicao>.cloudfront.net`.

<!-- IMG 06-site-https | Site publicado via HTTPS -->

## Evidências de testes

> As saídas em texto são **ilustrativas** (resultado esperado). Os testes de cache e de acesso direto ainda não têm screenshot.

```bash
DOMINIO="dxxxxxxxxxxxxx.cloudfront.net"
DIST="EXXXXXXXXXXXXX"
```

### Cache: Miss → Hit

```bash
curl -I "https://$DOMINIO/index.html"   # repetir duas vezes
```

```text
1.º pedido:  x-cache: Miss from cloudfront
2.º pedido:  x-cache: Hit from cloudfront
```

Se o objeto já estiver em cache, o primeiro pedido pode logo devolver `Hit`.

<!-- IMG 07-x-cache-miss | Primeiro pedido: Miss from cloudfront -->

<!-- IMG 08-x-cache-hit | Segundo pedido: Hit from cloudfront -->

### Acesso direto ao S3 bloqueado

```bash
curl -I "https://$BUCKET.s3.$REGION.amazonaws.com/index.html"
```

```text
HTTP/1.1 403 Forbidden
```

<!-- IMG 09-s3-403 | Acesso direto ao S3 devolve 403 -->

### Atualização de conteúdo e invalidação

Depois de alterar `site/index.html`:

```bash
aws s3 sync ./site "s3://$BUCKET" --cache-control "max-age=300"
aws cloudfront create-invalidation --distribution-id "$DIST" --paths "/*"
```

Sem invalidação, a versão antiga pode continuar a ser servida até expirar o TTL (aqui, 5 minutos). A invalidação limpa a cache do CloudFront, **não** a do browser.

![Invalidação de /* em curso](images/06-invalidation-versao2.png)

## Notas para o Exame AWS SAA-C03

### OAC vs. OAI

| | OAC (recomendado) | OAI (legado) |
|---|---|---|
| Autenticação | *Service principal* + SigV4 | Identidade especial do CloudFront |
| Objetos cifrados com SSE-KMS | Suportado | Não suportado sem soluções adicionais |
| `PUT` / `DELETE` para o S3 | Suportado | Limitado |
| Regiões lançadas após dez. 2022 | Suportado | Não suportado |

Nenhum dos dois funciona com o *S3 website endpoint*, que o CloudFront trata como *custom origin*.

### Porque é que um bucket privado devolve 403?

- **Acesso direto:** o pedido é anónimo e nenhuma política o autoriza.
- **Ficheiro inexistente via CloudFront:** sem a permissão `s3:ListBucket`, o S3 devolve **403 em vez de 404**, para não revelar que objetos existem. Por isso se configuram páginas de erro para **ambos** os códigos.

### Certificados ACM e `us-east-1`

Para usar um domínio próprio, o certificado ACM associado à distribuição tem de ser pedido ou importado em **`us-east-1`**, independentemente da região do bucket. O domínio `*.cloudfront.net` já inclui HTTPS.

### CloudFront vs. AWS Global Accelerator

| | CloudFront | Global Accelerator |
|---|---|---|
| Camada | 7 (HTTP/HTTPS) | 4 (TCP/UDP) |
| Cache | Sim | Não |
| Endereços | Nome DNS | IPs *anycast* estáticos |
| Casos típicos | Sites, APIs, vídeo | Jogos, VoIP, IoT, *failover* rápido entre regiões |

Regra prática: **conteúdo que se pode guardar em cache → CloudFront**; **IP fixo ou protocolo não HTTP → Global Accelerator**.

### Custos de invalidação

- Em *pay-as-you-go*, os primeiros **1000 caminhos por mês** (por conta) são gratuitos; depois, cerca de **0,005 USD por caminho**.
- `/*` conta como **um único caminho**, mas obriga a voltar a encher toda a cache.
- Em produção, é preferível usar **nomes de ficheiro versionados** (ex.: `app.3f9a.css`).

## Limpeza de recursos (Cleanup)

1. **Plano *flat-rate*, se existir:** cancelar em **Manage plan**. A distribuição só pode ser eliminada depois de terminar o ciclo de faturação.
2. **Desativar** a distribuição (**Disable**) e aguardar o *deploy*.
3. **Eliminar** a distribuição.
4. Eliminar o OAC em **CloudFront → Origin access**.
5. Esvaziar e eliminar o bucket:

```bash
aws s3 rm "s3://$BUCKET" --recursive
aws s3api delete-bucket --bucket $BUCKET --region $REGION
```

Com *versioning* ativo, é preciso eliminar também todas as versões antes de apagar o bucket. Verifique ainda se ficaram recursos associados, como uma *web ACL* do AWS WAF.

## Referências

- [Restringir o acesso a uma origem Amazon S3](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html)
- [Requisitos de certificados SSL/TLS no CloudFront](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cnames-and-https-requirements.html)
- [Custos de invalidação](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/PayingForInvalidation.html)
- [Eliminar uma distribuição](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/HowToDeleteDistribution.html)
