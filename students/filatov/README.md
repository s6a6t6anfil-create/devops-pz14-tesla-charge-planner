# Tesla Charge Planner

Філатов Олександр Юрійович, КН-42. Підсумкове ПЗ14 DevOps.

Невеликий власний вебзастосунок оцінює енергію, час і вартість заряджання Tesla за ємністю батареї, поточним та цільовим зарядом, потужністю, тарифом і ефективністю. Він не є прикладом NodeApp із лекцій, не підключається до автомобіля й не збирає персональні дані. Потужність моделюється сталою; taper, температура й балансування не враховані.

Побудовано на викладацькому https://github.com/Max-K44/devops-template, версія 72ac708e5651d37c4ac6daa43aab77510bb6e368. Код цієї роботи — students/filatov/. Оригінальні README викладача залишено. Реально виконаний CI/CD, Docker Hub push і запуск EC2 ще не підтверджені; локальну готовність див. LOCAL_VALIDATION.txt.

## Застосунок

- Node.js24, лише стандартні модулі; сторонніх npm залежностей немає.
- GET / — український вебінтерфейс; GET /healthz — стан.
- POST /api/plan — JSON з capacityKwh, currentPercent, targetPercent, powerKw, pricePerKwh, efficiencyPercent.
- Приклад 75кВт·год, 20→80%, 7.4кВт, 8грн/кВт·год, ефективність90%: батарея45кВт·год, мережа50кВт·год, час6.76год, вартість400грн.
- Числа перевіряються за діапазонами; ціль вище поточного рівня. Немає даних або некоректний JSON — HTTP400; не JSON —415; невідомий маршрут —404.

## Локальний запуск і тести

```sh
cd students/filatov
npm test
python3 test/deploy_test.py
npm start
```

Відкрийте http://127.0.0.1:3000/. PORT і HOST — змінні сервера; за замовчуванням порт3000 та loopback127.0.0.1. У контейнері HOST=0.0.0.0.

```sh
docker build -t tesla-charge-planner:local .
docker run --rm --name optima-pz14-local --read-only --cap-drop ALL \
  --security-opt no-new-privileges --memory 192m --cpus .5 \
  -p 127.0.0.1:8124:3000 tesla-charge-planner:local
curl http://127.0.0.1:8124/healthz
curl -H 'Content-Type: application/json' \
  -d '{"capacityKwh":75,"currentPercent":20,"targetPercent":80,"powerKw":7.4,"pricePerKwh":8,"efficiencyPercent":90}' \
  http://127.0.0.1:8124/api/plan
```

Dockerfile виконує тести в окремій стадії, копіює в фінальний node:24-alpine лише потрібні src і package.json, запускає від node, містить HEALTHCHECK. Немає npm install/зайвих залежностей. .dockerignore виключає Terraform, deploy, .git, ключі та локальні артефакти. Порт8765 не використовується.

## Увесь пайплайн

Робочий workflow — **кореневий** .github/workflows/filatov.yml; GitHub не шукає виконувані workflow під students/filatov/.github. Каталог із шаблону містить пояснення цього правила.

1. Push у main або PR із відповідними шляхами запускає тести й локальну Docker-збірку на GitHub runner.
2. Публікація образу дозволена лише з main, не PR, з ENABLE_PZ14_PUBLISH=true та environment docker-pz14. Вона не має AWS-доступу. Лише після успішної публікації ENABLE_PZ14_DEPLOY=true та окреме environment ec2-pz14 дозволяють доставку. Перед увімкненням перевірити захист environment/гілки, поточний код, погоджені ресурси й бюджет. Без gate нових ресурсів чи Docker push немає.
3. Збирається та пушиться публічний Docker Hub образ DOCKER_USERNAME/tesla-charge-planner:<повний commit SHA>. Це окремий репозиторій образів; старий mechanic7706/nodeapp не перезаписується.
4. Terraform автоматично створює або узгоджує окремий EC2 optima-devops-pz14, SG optima-pz14-*, зашифрований root gp3 10GiB у eu-north-1. Тип t3.micro, Standard CPU credits, IMDSv2. Існуюча погоджена subnet/AMI/key pair тільки використовуються. Існуючі EC2/ключі/томи/SG ПЗ9/ПЗ12 не імпортуються та не змінюються.
5. SSH TCP22 відкрито лише для поточного IPv4 GitHub runner /32. HTTP3000 — лише для погодженого клієнта /32. Bootstrap встановлює Docker через офіційний підписаний Ubuntu Noble apt repo та задає навчальне автостоп-вікно110хв. Жодних приватних ключів в user_data немає.
6. Для довіри SSH public host key береться з **автентифікованої AWS GetConsoleOutput** саме створеного instance ID. Bootstrap друкує тільки public Ed25519 key з визначеним маркером. Parser перевіряє InstanceId і wire-формат ключа. Якщо bootstrap ще не вивів ключ, отриманий кандидат звіряється з SHA256-відбитком Ed25519 з автентифікованого AWS GetConsoleOutput. StrictHostKeyChecking=yes діє в обох випадках.
7. Через pinned SSH доставляється команда запуску exact image. Remote script ще раз звіряє instance-id через IMDSv2, замінює лише свій labeled container optima-pz14, перевіряє /healthz, реальний розрахунок API і Docker health=healthy. Немає доступу до інших контейнерів або БД.
8. Cleanup trap закриває обидва вхідні правила. Цільовий cleanup plan додатково відхиляє створення, заміну чи видалення поза цими двома правилами. Втрата runner або закінчення AWS сесії може завадити trap: оператор завжди перевіряє SG і за потреби прибирає лише ці правила вручну. Після перевірки workflow запитує зупинку EC2. Сервер залишається для окремого погодженого destroy; автостоп не видаляє диск або backend.

## GitHub Secrets

Назви відповідають умові викладача. DOCKER_USERNAME/DOCKER_TOKEN налаштовуються в docker-pz14; AWS_* та EC2_SSH_KEY_B64 у ec2-pz14. DOCKER_USERNAME потрібен також у ec2-pz14 для адреси публічного образу. Значень у коді/архіві немає.

| Назва | Призначення |
| --- | --- |
| DOCKER_USERNAME | Погоджений Docker Hub login, наприклад власний account. |
| DOCKER_TOKEN | Scoped Docker Hub PAT із push до окремого tesla-charge-planner; його строк і scope перевіряються перед прогоном. |
| AWS_ACCESS_KEY_ID | Лише явно погоджені AWS credentials для цього pipeline. |
| AWS_SECRET_ACCESS_KEY | Парна частина погоджених AWS credentials. |
| AWS_SESSION_TOKEN | Обов’язково разом із тимчасовою AWS сесією. |
| EC2_SSH_KEY_B64 | Погоджений приватний SSH ключ відповідної EC2 key pair, base64. |

Не створювати постійні IAM access keys лише заради назви в методичці: можна передати явно погоджені тимчасові STS credentials з session token; вони мають строк дії. Альтернатива OIDC потребує окремого рішення й зміни workflow. Наявність попередніх секретів з іншими назвами не дає дозволу їх читати, копіювати або розширювати доступ.

## GitHub Variables

- ENABLE_PZ14_PUBLISH: false за замовчуванням; true лише після погодження GitHub/Docker Hub.
- ENABLE_PZ14_DEPLOY: false за замовчуванням; окреме погодження AWS. Можна виконати публікацію без AWS, залишивши цей gate false.
- PZ14_AWS_ACCOUNT_ID: погоджений12-значний account; AWS action і provider перевіряють його.
- PZ14_TF_STATE_BUCKET: вже погоджений приватний S3 backend bucket у eu-north-1.
- PZ14_AMI_ID: перевірений Canonical Ubuntu24.04 amd64 AMI; owner099720109477.
- PZ14_SUBNET_ID: існуюча погоджена public subnet із route до Internet Gateway.
- PZ14_KEY_NAME: ключ із відповідним EC2_SSH_KEY_B64; не PEM шлях.
- PZ14_APP_CLIENT_CIDR: необов’язковий публічний IPv4 клієнта /32. Порожнє значення залишає TCP3000 закритим.
- PZ14_EXISTING_HOST_PIN: необов’язкова пара instance ID і відбитка SHA256, зчитаного з автентифікованої AWS-консолі під час першого старту. Використовується лише для цього instance ID після перезапуску, якщо поточний журнал більше не містить відбитка.
- PZ14_AWS_ROLE_ARN: ARN ролі OIDC для середовища ec2-pz14. Якщо задано, AWS-ключі у GitHub не потрібні.

## Terraform state і підготовка backend

Ephemeral GitHub runner не може бути єдиним власником локального state. Потрібен **заздалегідь погоджений** S3 bucket із Block Public Access, encryption, versioning і окремим ключем students/filatov/pz14/terraform.tfstate. Backend використовує use_lockfile=true. Policy має дозволяти лише потрібний state object/lock і мінімальні S3 list permissions. Bucket не створюється автоматично цим кодом, не знищується разом з EC2; випадкове видалення state може втратити керування ресурсами. Сам state/plan не завантажуються у публічний репозиторій чи Actions artifacts.

AWS pipeline credentials потребують окремого review least privilege: доступ до backend/lock, read-only VPC/subnet/AMI/console output, створення/керування лише своїми EC2/SG/томом/тегами та видалення своїх ingress rules. Не давати AdministratorAccess і не змінювати SCP. Якщо конкретні дозволи або сервіс недоступні — зупинити прогін.

## Локальна Terraform перевірка без AWS

```sh
cd students/filatov/infra
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
terraform test
```

terraform test використовує тільки mock_provider: п’ять сценаріїв перевіряють закриті порти, два /32, відхилення0/0 і неправильного регіону. Це **не реальний AWS plan**, не перевірка доступності AMI, IAM, коштів чи ресурсу.

Для реальної інфраструктури спочатку погодити ресурси/витрати й backend, передати тільки локальні TF_VAR_aws_account_id, TF_VAR_ami_id, TF_VAR_subnet_id, TF_VAR_key_name і потрібні CIDR. У neutral terraform.tfvars немає операційних значень. Init із погодженим S3 backend потрібен перед справжнім plan/apply:

```sh
terraform init -backend-config="bucket=<approved-private-bucket>" \
  -backend-config="key=students/filatov/pz14/terraform.tfstate" \
  -backend-config="region=eu-north-1" -backend-config="encrypt=true" \
  -backend-config="use_lockfile=true"
terraform plan -out=create.tfplan
# Лише після огляду та явного погодження:
terraform apply create.tfplan
```

Не запускати цей фрагмент для ПЗ9/ПЗ12 state. Витрати залежать від Stockholm EC2 тарифу/кредитів, часу роботи, public IPv4, диска10GiB, трафіку та S3 state/requests. Зафіксувати бюджет і час до apply. Збережені ресурси з попередніх робіт не є згодою на нові.

## Приймання та прибирання

Потрібні справжні: Docker build/run локально, GitHub run URL успішного main pipeline, commit SHA, Docker Hub tag/digest, Terraform outputs, container health та API результат на EC2. Скріншот локального тесту не доводить cloud deploy. Для HTTP із клієнтського /32 потрібна перевірка під час відкритого вікна; після cleanup порт закритий.

Після перевірки вимкнути gate, упевнитися у відсутності SSH/HTTP ingress. Погоджений destroy-plan має стосуватися **лише адрес aws_instance.pz14, aws_security_group.pz14 і власних правил** у цьому backend. Existing subnet/AMI/key pair/S3 bucket/ПЗ9/ПЗ12 не видаляти. Root volume видаляється разом із новим EC2: прибирання потребує окремого дозволу.

```sh
terraform plan -destroy -out=destroy.tfplan
# Лише для звіреного state/account/region та погодженого списку:
terraform apply destroy.tfplan
terraform state list
```

Перевірити terminated instance, відсутні SG/новийдиск, порожній список керованих ресурсів. Нову публічну GitHub repo, Docker Hub repo, backend, ключі, Secrets і AWS ресурси не створено цією локальною підготовкою.

## Джерела

- https://github.com/Max-K44/devops-template
- https://docs.docker.com/build/building/best-practices/
- https://developer.hashicorp.com/terraform/language/backend/s3
- https://docs.aws.amazon.com/cli/latest/reference/ec2/get-console-output.html
- https://docs.aws.amazon.com/IAM/latest/UserGuide/id_credentials_temp_use-resources.html
