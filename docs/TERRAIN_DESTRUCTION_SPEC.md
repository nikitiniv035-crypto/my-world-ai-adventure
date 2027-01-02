# Спецификация исследования: разрушение terrain-блоков

## Текущий статус одноуровневого копания (02.01.2027)

- 🟢 **Проверено автоматическими тестами (Godot 4.3 headless CI):** удаление одной верхней terrain cell до Y=0, видимая геометрия, ConcavePolygonShape3D collision, raycast, падение CharacterBody3D на дно, боковые стенки, cross-chunk update, outer world walls, UI action, dirt ×1, транзакция world delta + player state, reload, journal recovery, per-world isolation, отказ при полном инвентаре и A* обход выемок/перенаправление цели из ямы.
- 🟢 **Проверено автоматическими тестами:** нетронутые чанки остаются на HeightMapShape3D; изменённые и соседние граничные чанки используют ConcavePolygonShape3D.
- 🟡 **Требует проверки:** производительность и память на Android, работа на Xiaomi 14T, физический stutter при копании в активной сцене.
- 🟡 **Запланировано отдельно:** многослойная шахта/углубление ниже Y=0, добыча новых типов ресурсов, защита NPC/животных от попадания в выемки.
- Текущий результат — только одноуровневая выемка до Y=0. Он не означает, что вся система mining/underground завершена.

## Цель

Добавить в приключенческий игровой цикл настоящее копание: игрок выбирает земляной блок, разрушает его, видит изменение геометрии и коллизии мира, получает материал, а изменение сохраняется в конкретном мире. Это не фермерская механика.

## Текущее подтверждённое устройство terrain

- `scripts/world.gd` генерирует чанки 16×16.
- Верхняя поверхность строится из двух треугольников на ячейку по четырём значениям `_vertex_height`.
- Высоты вершин вычисляются из FastNoiseLite и словаря `height_overrides`.
- Коллизия terrain — `HeightMapShape3D` размером 17×17 на чанк.
- `set_terrain_vertex_height` сохраняет высоты отдельных вершин и перестраивает загруженные чанки.
- Сохранённые placed blocks — отдельные кубы; это не означает, что исходный terrain уже представлен отдельными разрушаемыми блоками.

## Техническая оценка

- 🟢 Подтверждено кодом: высоты terrain сохраняются по вершинам; размещённые блоки хранятся отдельно; чанки перестраиваются после изменения дельты.
- 🟡 Требует прототипа: корректное разрушение одной terrain-ячейки с изменением видимой геометрии, коллизии, навигации и сохранения без воздействия на соседние ячейки.
- 🟡 Требует прототипа: производительность альтернативной чанковой коллизии на Android и корректность на границах чанков.
- 🔴 Не подходит как полноценное решение: просто понизить четыре общие вершины ячейки. Вершины разделяются соседними ячейками, поэтому действие изменит несколько ячеек и даст плавную деформацию, а не удаление одного блока.
- 🔴 Не подходит как полноценное решение: менять только текст/инвентарь или скрывать объект без изменения геометрии и коллизии.

## Направление технического эксперимента

Проверить минимальный chunk mesh на отдельных voxel cells:
1. Сохранить детерминированную исходную высоту/слой terrain.
2. Добавить sparse-словарь удалённых terrain cells в world delta.
3. Генерировать видимые верхние и боковые грани с учётом соседних ячеек и удалённых ячеек.
4. Создавать collision из той же геометрии, чтобы визуальная поверхность и физика совпадали.
5. Проверить raycast-определение координаты блока и действие «Копать».
6. Списывать/добавлять предмет только через gameplay transaction, связывая world delta и player state.
7. Проверить повторную загрузку, границы чанков, соседние блоки, установку построенных блоков и A*.

До принятия решения нужно сравнить:
- перестройку чанка в SurfaceTool + ConcavePolygonShape3D;
- альтернативную блочную модель только для разрушаемого верхнего слоя, сохранив текущую HeightMap для глубинной основы.

Не менять текущую terrain-архитектуру до прототипа, показывающего корректную геометрию, коллизию и приемлемую стоимость.

## Критерии проверки

- Удаляется ровно выбранная ячейка, а соседние ячейки остаются неизменными.
- Raycast после удаления попадает в фактическую новую поверхность/грань.
- Игрок не проваливается через оставшийся terrain и не проходит сквозь неразрушенные блоки.
- Результат сохраняется после перезапуска и изолирован между world_id.
- Получение земли и изменение world delta/player inventory фиксируются одной транзакцией.
- Соседние чанки корректно обрабатывают блоки на общей границе.
- Smoke tests проверяют геометрию/состояние/сохранение; Godot CI проверяет импорт, запуск и регрессии.
- Android export не считается проверкой физики/производительности на Xiaomi 14T.

## Результат первого technical spike

Создан изолированный прототип `scripts/terrain_cell_mesh_builder.gd` (не подключён к runtime world.gd):
- строит верхние грани неповреждённых ячеек;
- для удалённой ячейки строит нижнюю грань на Y=0;
- строит боковые грани со стороны соседней удалённой ячейки;
- не строит внутреннюю стенку между двумя соседними удалёнными ячейками;
- создаёт `ConcavePolygonShape3D` из того же набора треугольников, что используется для визуального mesh;
- принимает глобальные координаты удалённых ячеек, поэтому может учитывать удалённую ячейку за границей текущего чанка.

Добавлены smoke-проверки:
- нетронутый чанк 3×3: 18 верхних треугольников;
- одна удалённая центральная ячейка: 8 верхних ячеек, дно и 4 боковые стенки;
- совпадение массива collision faces с вершинами визуального mesh;
- две соседние удалённые ячейки без внутренней стенки;
- открытая боковая стенка на границе чанка.

Предварительное ограничение: прототип моделирует одноклеточную выемку до Y=0, а не многослойную шахту. Он не меняет `world.gd`, не сохраняет удалённые ячейки, не выдаёт землю и пока не подключён к raycast/UI/transaction. Использование concave collision требует проверки стабильности CharacterBody3D и стоимости пересборки на целевом Android.

## Статус

**Исследуется.** Изолированный mesh/collision prototype и автоматические проверки геометрии прошли Godot 4.3 CI (runs 326–328 SUCCESS). Physics runtime test, интеграция в world.gd и persistence не начаты. Следующий шаг — разобрать результаты CI, исправить ошибки, затем провести physics smoke test падения/стояния персонажа над ячейкой и в выемке.


## Physics smoke test — добавлен, ожидает CI

В tests/smoke_test.gd добавлен изолированный тест реальной физической сцены Godot:
- StaticBody3D получает ConcavePolygonShape3D из mesh builder;
- первый CharacterBody3D должен остаться на нетронутой поверхности;
- второй CharacterBody3D должен упасть через удалённую ячейку и остановиться на дне Y=0;
- raycast сверху должен попасть в дно;
- горизонтальный raycast из выемки должен попасть в боковую стенку.

Ожидаемый маркер: SMOKE_TERRAIN_CONCAVE_PHYSICS_OK.

Первая версия physics smoke test дошла до проверок raycast после успешной проверки положения обоих CharacterBody3D, но raycast дна сначала пересекал самого тестового персонажа. Запросы исправлены: оба actor RID исключаются из raycast.

Статус: **Проверено автоматическими тестами (headless Linux, Godot 4.3)**. Godot validation run 336 / ID 53259666450 — SUCCESS; job log содержит SMOKE_TERRAIN_CONCAVE_PHYSICS_OK и SMOKE_TEST_OK. Подтверждены опора на исходной поверхности, падение CharacterBody3D в выемку, приземление на дно и raycast в дно/стенку. Это не доказывает производительность/стабильность на Android или Xiaomi 14T.


## Benchmark стоимости чанкового построения — ожидает CI

В tests/smoke_test.gd добавлен сравнительный замер девяти чанков 16×16 для трёх сценариев:
- intact — без удалённых ячеек;
- sparse — одна удалённая ячейка в каждом чанке;
- dense — группа 4×4 удалённых ячеек в каждом чанке.

Измеряется суммарное время построения mesh + ConcavePolygonShape3D и количество вершин. Benchmark не имеет фиксированного временного порога: GitHub runner не является целевым Android-устройством. Не измеряются пиковая память, стоимость физического broadphase и перестройка в реальной активной сцене.


Первый запуск benchmark прошёл все предыдущие smoke-проверки, включая concave physics, и построил все три сценария, но завершился ошибкой форматирования диагностической строки. Форматирование исправлено; численные измерения ожидают повторного CI.


Первый единичный Linux CI sample (run 345): девять чанков 16×16, mesh + ConcavePolygonShape3D — intact 17.590 мс, sparse 17.705 мс, dense 17.765 мс; вершин 13.824 / 14.040 / 14.688. Это только ориентировочное измерение одного GitHub runner sample, не frame time и не Android performance. Benchmark обновлён до пяти повторов с медианой; окончательные цифры ожидаются.


## Benchmark: пяти повторов медиана

Godot validation run 348 / ID 53260040156, commit a495b27e655b6525a08f862a359fd16b31b6633d — SUCCESS. Пять повторов сборки девяти чанков 16×16, медианное суммарное время:
- intact: 19.462 мс;
- sparse: 19.311 мс;
- dense: 19.422 мс.

Количество вершин: 13,824 / 14,040 / 14,688. Разница времени в пределах ~1%; нельзя трактовать небольшие отклонения как ускорение/замедление. Это Linux headless build-time mesh + ConcavePolygonShape3D, не frame time. Не измерены установка/замена shape в активном PhysicsServer, broadphase, рендеринг, пиковая память и Android.

Следующая обязательная проверка перед интеграцией: эксперимент с обновлением ConcavePolygonShape3D у существующего StaticBody3D, чтобы оценить стоимость PhysicsServer update и отсутствие кадра без коллизии. Затем проверить стратегию rebuild на границах чанков.


## Эксперимент обновления активной физической сцены — ожидает CI

Добавлен тест, который создаёт девять активных StaticBody3D для 3×3 чанков 16×16. Пять раз для каждого тела назначается новый ConcavePolygonShape3D, после чего ожидается physics_frame и проверяется:
- raycast в удалённой центральной ячейке попадает в новое дно Y=0;
- raycast в соседней нетронутой ячейке продолжает попадать на верхнюю поверхность Y=2.

Измеряется медианное время сборки и назначения девяти новых collision shapes до следующего physics_frame. Это проверяет реальное обновление активных коллайдеров в headless physics scene, но не rendering, пиковую память, Android performance или отсутствие визуального stutter на целевом устройстве.


## Live collision replacement — автоматическая проверка пройдена

Godot validation run 355 / ID 53260215779 — SUCCESS. Созданы девять активных StaticBody3D (3×3 чанка 16×16); пять циклов выполняли замену CollisionShape3D.shape на новые ConcavePolygonShape3D. После каждого physics_frame raycast подтвердил дно удалённой ячейки Y=0 и сохранение соседней верхней поверхности Y=2.

Медианное время полного цикла для девяти чанков — 18.848 мс (Linux headless CI; включает построение геометрии/коллизий, назначение shapes и ожидание следующего physics_frame). Это не является Android frame-time и не подтверждает отсутствие stutter/временного промежутка на устройстве. Проверка не измеряет пик памяти.

Следующая проверка — разрушение ячейки на границе чанков с одновременной заменой двух соседних chunk shapes и проверкой обоих raycast после physics_frame.


## Cross-chunk physics — ожидает CI

Тестирует две соседние активные chunk collision shapes по обе стороны границы X=16. Удалены соседние ячейки (15,8) и (16,8). Проверяются:
- raycast в оба дна;
- верхние поверхности соседних неповреждённых ячеек;
- отсутствие внутренней вертикальной стенки между смежными выемками;
- наличие внешних боковых стенок по обе стороны.

До успешного Godot CI корректность cross-chunk physics не подтверждена.


## Cross-chunk physics — PASS

Godot validation run 361 / ID 53260370528 — SUCCESS. На границе X=16 обновлены две активные соседние chunk collision shapes с удалением соседних ячеек (15,8) и (16,8). Проверено:
- оба raycast в дно выемок попадают на Y=0;
- нетронутые соседние поверхности остаются на Y=2;
- внутренней стены между удалёнными ячейками нет;
- внешние боковые стенки с обеих сторон присутствуют.

В том же runner sample: builder median 15.378 мс (9 чанков, intact), 15.310 мс (sparse), 15.354 мс (dense); live replacement median 15.102 мс. Другой runner sample ранее дал 18.848 мс для live replacement (~20% расхождения), поэтому эти значения нельзя считать стабильным performance target. Они не относятся к Android.

**Итог технического spike:** геометрия, базовая физика, обновление активных коллайдеров и cross-chunk collision подтверждены автоматическими Godot 4.3 tests. Следующий этап — аудит runtime lifecycle/persistence/transaction/raycast и план интеграции. Не считать копание реализованным: runtime world.gd ещё использует HeightMapShape3D.


## Runtime integration audit

Аудит текущей реализации выявил:
- world.gd строит terrain через SurfaceTool и использует HeightMapShape3D с CollisionShape3D offset в центр чанка; mesh builder использует локальные координаты от (0,0) и collision offset zero.
- В world delta schema v1 шесть секций. Новая секция removed_terrain_cells добавлена как optional Dictionary с default {} для старых сохранений и старых transaction journal. Версия schema не повышается; SaveManager валидирует новую секцию, если она присутствует.
- Player raycast пока возвращает для terrain только kind=ground/position; BuildUI ground context пока предлагает только осмотр. Требуется передавать cell + normal и добавить действие «Копать».
- Gameplay transaction уже позволяет зафиксировать полный candidate world delta вместе с candidate player state. Для копания reward предполагается dirt ×1; инвентарь сначала проверяется на возможность добавления, затем world+inventory сохраняются одним transaction.
- При runtime интеграции нужно сохранять world-edge walls, менять только terrain mesh/collider у существующего chunk StaticBody3D, не удаляя дочерние деревья/placed blocks, и перестраивать соседний чанк при dig на границе. Чанки без выемок должны продолжать использовать HeightMapShape3D.
- Текущий BOTTOM_Y=0 — только одноуровневая выемка, не многослойная шахта. Повторно копать дно нельзя. Нельзя копать клетки, занятые деревом, постройкой или placed block.

## Следующий интеграционный этап

1. Добавить в TerrainCellMeshBuilder внешние стены только на границах мира.
2. Подключить builder к _create_chunk условно: HeightMap для обычного чанка; mesh + ConcavePolygonShape3D, если в чанке или в соседней граничной полосе есть removed cell.
3. Реализовать targeted update TerrainMesh.mesh и CollisionShape3D.shape у существующего StaticBody3D, не удаляя остальные дочерние объекты.
4. Реализовать commit_terrain_dig через gameplay transaction; сначала проверить возможность добавить dirt ×1, затем записать candidate world delta + player state и только после успеха применить runtime removal.
5. Добавить terrain cell + surface normal в player raycast и кнопку «Копать» в контекстное меню для допустимой нетронутой ячейки.
6. Добавить smoke tests: old save compatibility, dig transaction/recovery, reload persistence, per-world isolation, boundary rebuild и регрессии tree/block/UI.


## World boundary walls — добавлены в builder, ожидают CI

Исходный runtime world.gd создаёт внешние вертикальные стены по четырём границам карты. Чтобы при переходе edge chunk на ConcavePolygonShape3D эти стены не пропадали, TerrainCellMeshBuilder теперь принимает world_min_cell/world_max_cell_exclusive и добавляет соответствующие стены как в visual mesh, так и в collision faces. Проверка охватывает угол карты (-128,-128), включая стену при нетронутых ячейках и совпадение mesh/collision.


Проверка внешних стен прошла Godot validation run 379 / ID 53260940320 — SUCCESS. Smoke suite также повторно подтвердил mesh, concave physics, live shape replacement, cross-chunk physics и полный gameplay regression suite.


## Conditional runtime chunk generation — ожидает CI

scripts/world.gd теперь выбирает collision/mesh path при создании чанка:
- без removed cell в чанке и одноклеточной граничной полосе — прежний SurfaceTool + HeightMapShape3D;
- при наличии удалённой ячейки или соседней ячейки через границу — TerrainCellMeshBuilder + ConcavePolygonShape3D.

Для concave path collision shape располагается в начале чанка (Vector3.ZERO); для HeightMap сохраняется прежний center offset. Передаются глобальные removed_terrain_cells и границы мира. Деревья и placed blocks создаются прежними циклами. Добавлен тест выбора двух concave чанков вокруг boundary excavation и сохранения HeightMap для удалённого чанка.


Conditional runtime chunk generation проверена Godot validation run 389 / ID 53261310325 — SUCCESS. Smoke test подтвердил переключение на ConcavePolygonShape3D для изменённого чанка и соседнего чанка на границе, сохранение HeightMapShape3D для независимого чанка и корректный zero offset concave shape. Полный regression suite прошёл.

Пока не реализованы live update существующих чанков, копание через UI, transaction reward, persistence round-trip выемки и per-world isolation test.


## Dig action + gameplay transaction — ожидает CI

Реализован runtime path:
- Player raycast возвращает координату terrain cell и normal поверхности.
- BuildUI показывает «Копать» только на верхней поверхности, если world.can_dig_terrain_cell разрешает действие.
- Player проверяет возможность добавить dirt ×1 в candidate inventory.
- World заранее строит новую геометрию всех затронутых загруженных чанков; затем фиксирует removed_terrain_cells + candidate player inventory через существующий gameplay transaction; после успеха заменяет mesh/collision на существующих chunk nodes.
- При отказе транзакции runtime state не меняется. Trees/placed blocks не удаляются, поскольку меняются только TerrainMesh и CollisionShape3D.
- Тесты должны подтвердить transaction, persistence/reload, UI action, full inventory rejection, live raycast и boundary chunk update.

Статус: **Реализовано, ожидает проверки**. Дополнительно необходимы crash recovery test для terrain removal journal и per-world isolation.


## First end-to-end terrain dig smoke — PASS

Godot validation run 402 / ID 53261848117 — SUCCESS. Smoke test подтвердил:
- запрет копания под зданием и деревом;
- добавление dirt ×1;
- транзакционную запись removed_terrain_cells + player inventory;
- live replacement HeightMap → ConcavePolygonShape3D;
- raycast дна Y=0 и сохранность соседней поверхности Y=2;
- reload world delta;
- действие «Копать» из ground context menu;
- отказ при полном инвентаре.

Остаются crash-recovery test для terrain-specific transaction journal и per-world isolation. Android runtime не проверялся.


Дополнены обязательные проверки:
- transaction journal backup recovery должен восстановить removed_terrain_cells вместе с world delta;
- при переключении из мира с двумя выемками в другой мир removed_terrain_cells должен быть пустым, а при возврате должны восстановиться исходные выемки.


## Transaction recovery + per-world isolation — PASS

Godot validation run 409 / ID 53262091577 — SUCCESS. Transaction journal backup recovery восстановил removed_terrain_cells вместе с world delta; legacy journal без этой секции остаётся совместимым. При переключении в другой мир terrain removal state не протекает, при возврате выемки восстанавливаются.


Добавлен end-to-end test копания на границе чанков: удаляется cell (15,8) в chunk (0,0), одновременно обновляется соседний chunk (1,0); raycast проверяет дно, сохранность соседней поверхности и новую боковую стенку на X=16. Ожидает CI.


## Live cross-chunk dig — PASS

Godot validation run 425 / ID 53262897756 — SUCCESS. При копании cell (15,8) обновляются два загруженных чанка. Raycast подтверждает дно, соседнюю верхнюю поверхность и боковую стенку на границе X=16.

Для надёжного обновления PhysicsServer в runtime теперь заменяется сам CollisionShape3D node (старый удаляется, новый добавляется с подготовленным ConcavePolygonShape3D); StaticBody3D, TerrainMesh node, деревья и placed blocks остаются. Простая замена только shape resource у второго активного соседнего тела в эксперименте не обновляла raycast collision, хотя resource содержал faces.


## Navigation after terrain removal — ожидает CI

A* ранее использовал только _is_obstacle_cell и не знал о removed_terrain_cells. Добавлена отдельная _is_navigation_blocked_cell, учитывающая выемки, при этом правила размещения блоков не меняются. find_path и _nearest_walkable_cell используют новую проверку; цель внутри выемки перенаправляется к ближайшей walkable cell. После копания текущий маршрут игрока сбрасывается, чтобы не использовать устаревшие waypoint.


Navigation smoke test прошёл Godot run 435 / ID 53263348656 — SUCCESS: A* обходит dug cell, не включает её в waypoint и перенаправляет цель внутри выемки на ближайшую walkable cell. Текущий маршрут игрока сбрасывается после копания.


Android ARM64 debug APK export run 137 / ID 53263348708 — SUCCESS после добавления terrain digging и A* обхода выемок. Это только подтверждение export pipeline, не физический runtime или производительность на Xiaomi 14T. APK не устанавливался.
