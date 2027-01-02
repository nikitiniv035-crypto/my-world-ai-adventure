# Спецификация: выбрасывание и подбор предметов в мире

## Статус

**Исследуется.** Следующая задача этапа 2 по ROADMAP. Runtime-функциональность ещё не реализована.

## Цель

Разрешить игроку выбрасывать предметы из инвентаря в текущую локацию и затем подбирать их обратно через контекстное действие. Предметы должны переживать сохранение, перезагрузку мира и выгрузку/загрузку чанков.

## Ограничения первого среза

- Используются только существующие item_id: wood, stone, dirt.
- Первый прототип — выброс одного предмета из выбранного слота за действие. Количественный выбор/выброс всего стека не входит в первый срез.
- Предмет появляется на земле рядом с игроком; начальная реализация не использует ballistic impulse/RigidBody3D. Это намеренный технический предел, чтобы сначала подтвердить persistence и транзакции.
- Подбор выполняется нажатием на объект и контекстным действием «Подобрать», не автоматическим входом в радиус.
- Никакой экономики, новых предметов, крафта или AI-логики в этот этап не добавлять.

## Предлагаемая архитектура

### Runtime object

- Area3D + CollisionShape3D, группа world_pickup, метаданные drop_id, item_id, amount.
- Area не блокирует движение игрока; raycast игрока уже использует collide_with_areas = true.
- Визуал — компактная mesh-модель для wood/stone/dirt без отдельных тяжёлых сцен на каждый предмет.
- Объект является дочерним элементом chunk Ground, чтобы автоматически удаляться при выгрузке чанка и создаваться снова при загрузке из world delta.

### World delta

Добавить обратно совместимую optional секцию dropped_items: Dictionary и монотонный next_dropped_item_id: int.

Структура элемента:

    {
        "item_id": "wood",
        "amount": 1,
        "position": [x, y, z]
    }

Ключ словаря — стабильный ID вида drop_000001. Старые world delta без секции трактуются как пустой список предметов. WORLD_DELTA_SCHEMA пока остаётся 1, поскольку поле additive/optional; validator проверяет тип секции и валидность счётчика.

### Транзакции

**Выброс:**
1. Проверить выбранный слот и наличие хотя бы одного предмета.
2. Создать candidate inventory и списать 1 предмет.
3. Создать candidate world delta с новой записью dropped_items и увеличенным next_dropped_item_id.
4. Сохранить оба snapshot через существующий commit_world_transaction.
5. Только после успеха обновить runtime inventory и создать Area3D в загруженном чанке.

**Подбор:**
1. Проверить ID объекта и вместимость инвентаря для полного amount.
2. Создать candidate inventory с добавленным предметом.
3. Создать candidate world delta без выбранного drop_id.
4. Сохранить оба snapshot через тот же transaction.
5. Только после успеха применить inventory и удалить runtime Area3D.

При отказе транзакции runtime inventory и объект в мире остаются без изменений.

### Chunk streaming и миры

- _create_chunk создаёт только dropped items, позиция которых попадает в его границы.
- При выгрузке чанка runtime nodes удаляются, записи world delta сохраняются.
- При повторной загрузке чанка предметы создаются из dropped_items.
- activate_world очищает runtime dropped item state и загружает состояние выбранного мира; предметы не должны протекать между мирами.

### UI

- В inventory panel — действие «Выбросить 1» для выбранного непустого слота.
- Raycast распознаёт world_pickup; context menu показывает «Подобрать» и item/amount.
- Если инвентарь не вмещает весь предмет, подбор недоступен/отклоняется без удаления объекта.

## Проверки

1. Area3D pickup object распознаётся raycast с collide_with_areas=true.
2. Выброс уменьшает inventory и создаёт world delta + runtime object.
3. Подбор удаляет world object и возвращает item в inventory.
4. Full inventory не удаляет предмет.
5. Drop/pickup transaction journal recovery восстанавливает согласованные world delta и player state.
6. Перезагрузка мира восстанавливает предмет.
7. Переключение мира изолирует dropped items.
8. Chunk unload/reload удаляет/восстанавливает runtime node без потери записи.
9. Regression tests для копания, рубки, камня, строительства, NPC и world switching.
10. Android ARM64 export; физический Android runtime проверяется отдельно и не выводится из Linux CI.

## Технический прототип

Smoke test для raycastable Area3D в tests/smoke_test.gd (marker SMOKE_WORLD_PICKUP_AREA_RAYCAST_OK) прошёл Godot run 460 / ID 53264565295 — SUCCESS. Area3D с CollisionShape3D обнаруживается raycast при collide_with_areas=true без физической блокировки игрока. Android ARM64 debug export run 141 PASS; APK не устанавливался. Runtime persistence/chunk streaming/transaction/UI ещё не реализованы.

## Открытые ограничения

- Ballistic throwing и сохранение движущегося rigid body не входят в первый срез.
- Перемещение предмета между чанками при physics impulse не реализовано и потребует отдельного исследования.
- Не проверено влияние большого количества pickup nodes на Android; нужны лимиты/дистанционная выгрузка или объединение одинаковых предметов, если количество вырастет.
