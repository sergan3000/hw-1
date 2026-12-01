# ДЗ-1. Первый ETL-пайплайн: Rick and Morty API → PostgreSQL

Разовая выгрузка всех персонажей из публичного REST API в Postgres, поднятый в Docker. Весь ETL в одном ноутбуке `notebooks/etl.ipynb`.

## 1. Источник данных

**Rick and Morty API**, тип: REST API (JSON, без авторизации).

- Документация: https://rickandmortyapi.com/documentation/#character
- Endpoint: `GET https://rickandmortyapi.com/api/character?page=N`
- Объём: 826 персонажей, 42 страницы по 20 записей (на момент выполнения ДЗ)

Почему выбрал: нужен был API без ключей и регистрации, но с нормальной пагинацией и вложенными полями, чтобы в Transform было что делать, а не просто переложить таблицу. Плюс данные маленькие, весь прогон занимает секунд 10-15.

### Схема данных источника

Ответ состоит из блока `info` (пагинация) и массива `results`:

```json
{
  "info": {
    "count": 826,
    "pages": 42,
    "next": "https://rickandmortyapi.com/api/character?page=2",
    "prev": null
  },
  "results": [ ... ]
}
```

Поля одного персонажа:

| Поле | Тип | Комментарий |
| --- | --- | --- |
| `id` | int | уникальный id |
| `name` | string | |
| `status` | string | `Alive` / `Dead` / `unknown` |
| `species` | string | |
| `type` | string | подвид, чаще всего пустая строка |
| `gender` | string | `Female` / `Male` / `Genderless` / `unknown` |
| `origin` | object `{name, url}` | место происхождения |
| `location` | object `{name, url}` | последнее известное местоположение |
| `image` | string (url) | аватарка 300x300 |
| `episode` | array of string | ссылки на эпизоды, где появлялся |
| `url` | string | ссылка на сам ресурс |
| `created` | string (ISO 8601) | когда запись создана в API |

Пример строки (список эпизодов сокращён):

```json
{
  "id": 1,
  "name": "Rick Sanchez",
  "status": "Alive",
  "species": "Human",
  "type": "",
  "gender": "Male",
  "origin": { "name": "Earth (C-137)", "url": "https://rickandmortyapi.com/api/location/1" },
  "location": { "name": "Citadel of Ricks", "url": "https://rickandmortyapi.com/api/location/3" },
  "image": "https://rickandmortyapi.com/api/character/avatar/1.jpeg",
  "episode": [
    "https://rickandmortyapi.com/api/episode/1",
    "https://rickandmortyapi.com/api/episode/2",
    "..."
  ],
  "url": "https://rickandmortyapi.com/api/character/1",
  "created": "2017-11-04T18:48:46.250Z"
}
```

## 2. Целевая таблица

Postgres 15, таблица `raw.characters`, создаётся в `init/init.sql` при первом старте контейнера.

| Колонка | Тип | Откуда |
| --- | --- | --- |
| `character_id` | INTEGER, PK | `id` |
| `name` | TEXT NOT NULL | `name` |
| `status` | TEXT | `status` |
| `species` | TEXT | `species` |
| `subtype` | TEXT | `type` (пустая строка → NULL) |
| `gender` | TEXT | `gender` |
| `origin_name` | TEXT | `origin.name` |
| `location_name` | TEXT | `location.name` |
| `episodes_count` | INTEGER | длина массива `episode` |
| `first_episode` | INTEGER | минимальный номер эпизода из `episode` |
| `image_url` | TEXT | `image` |
| `created_at` | TIMESTAMPTZ | `created` |
| `loaded_at` | TIMESTAMPTZ | время загрузки/последнего обновления строки |

## 3. Архитектура

```mermaid
flowchart LR
    A[Rick and Morty API<br/>/api/character?page=N] -->|requests, пагинация по info.next| B[Extract<br/>list of dict]
    B -->|pandas.json_normalize| C[Transform<br/>типы, переименование,<br/>разворот вложенных полей]
    C -->|psycopg2 execute_values<br/>ON CONFLICT DO UPDATE| D[(PostgreSQL 15<br/>raw.characters)]
    subgraph Docker
        D
    end
```

Что происходит в ноутбуке:

1. **Extract** - идём по страницам, пока `info.next` не станет `null`. На таймауты, 429 и 5xx до 3 повторов с паузой 2/4 сек, на остальные 4xx сразу ошибка.
2. **Transform** - из `origin`/`location` берём только `name`, из списка эпизодов считаем количество и номер первого, `created` в timestamp, пустые строки в NULL, убираем дубли по id.
3. **Load** - upsert по `character_id`, поэтому повторный запуск не плодит дубли, а если что-то поменялось в API, строка обновится.
4. **Проверка** - `SELECT COUNT(*)` и первые 5 строк.

Логи пишутся в вывод ноутбука и в `logs/etl.log`.

## 4. Как запустить

Нужны Docker (с compose) и Python 3.10+.

```bash
git clone <ссылка на этот репозиторий>
cd hw-1

# 1. переменные окружения
cp .env.example .env
# в .env поменять POSTGRES_PASSWORD

# 2. поднять Postgres
docker compose up -d
docker compose ps        # статус должен стать healthy

# 3. окружение для ноутбука
python -m venv .venv
source .venv/bin/activate          # Windows: .venv\Scripts\activate
pip install -r requirements.txt

# 4. запустить ноутбук целиком
jupyter nbconvert --to notebook --execute notebooks/etl.ipynb --inplace
# или открыть через `jupyter notebook` и сделать Run All
```

Проверить результат из консоли:

```bash
docker compose exec postgres psql -U etl_user -d rickmorty -c "SELECT COUNT(*) FROM raw.characters;"
```

Если порт 5432 уже занят локальным Postgres, поменять `POSTGRES_PORT` в `.env` (например на 5433).

`init.sql` выполняется только когда volume пустой. Если таблицы почему-то нет, пересоздать с нуля: `docker compose down -v && docker compose up -d`.

## 5. Результат

Вывод последней ячейки ноутбука (проверка):

![результат](img/result.png)

## 6. Что можно улучшить

- Вынести код из ноутбука в обычный `.py` скрипт и запускать по расписанию (cron / Airflow), ноутбук оставить для разбора данных.
- Грузить инкрементально, а не всё каждый раз. У API нет фильтра по дате изменения, так что можно хотя бы начинать с последней страницы, которой ещё нет в БД.
- Сейчас эпизоды схлопнуты в два числа. Правильнее сделать отдельные таблицы `episodes`, `locations` и связку `character_episode`, тогда можно нормально строить аналитику.
- Сохранять сырой json (например в MinIO или в колонку `jsonb`), чтобы можно было пересчитать Transform без повторного похода в API.
- Добавить проверки качества данных (например, что `count` из `info` совпадает с числом загруженных строк) и тесты на функции трансформации.

При написании Readme.md использовал ИИ
