# Moat Wading

Los soldados de a pie pueden cruzar fosos caminando. Allí se mueven despacio, como en un pantano.

- Solo cuando no hay rodeo por tierra: una unidad con ruta terrestre la toma.
- El cursor de movimiento deja de mostrar «no se puede ir allí» sobre un foso o el terreno detrás cuando un soldado de a pie encabeza la selección.
- Hacer clic en un foso con soldados que pueden rellenarlo sigue rellenándolo (la orden propia del juego). Haz clic en el terreno detrás del foso para vadearlo.
- Puedes hacer clic dentro de un foso o al otro lado. Un grupo encabezado por un soldado de a pie vadea directamente hacia allí; los caballeros del grupo no pueden seguir y se quedan quietos.
- «Registrar órdenes de foso» (desactivado por defecto) escribe cada paso de una orden de foso en ucp3.log, para ver dónde se detiene.
- Los caballeros, arqueros a caballo, máquinas de asedio, trabajadores y animales siguen bloqueados por los fosos.
- Las unidades del jugador y de la IA siguen las mismas reglas.
- **Velocidad en foso**: en % de la velocidad en pantano, 50 por defecto (el doble de lento que en un pantano). **Armadura pesada** (piqueros, espadachines, espadachines árabes, el señor): 33 por defecto (tres veces más lento). Se aplica en cuanto un soldado entra en el agua.
- También en tu propio foso: donde una puerta permite rodearlo, los soldados de a pie solo vadean si rodear por la puerta tarda mucho más, contando lo lentos que son en el agua (ajustable, al menos 4 veces más por defecto).
- **La IA ataca murallas a través de fosos**: los soldados de a pie de la IA atacan murallas desde un foso lleno. Los caballeros y máquinas de asedio siguen necesitando tierra firme. Un soldado de a pie que no llega a su lugar en el foso no se pierde; ese lugar se omite un tiempo.
