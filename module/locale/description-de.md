# Moat Wading

Fußsoldaten können durch Burggräben laufen. Dort sind sie langsam, wie im Sumpf.

- Nur wenn es an Land keinen Weg gibt: Eine Einheit mit Landweg nimmt diesen.
- Der Bewegungszeiger zeigt über einem Burggraben oder dem Boden dahinter kein „Kann nicht dorthin“ mehr, wenn ein Fußsoldat die Auswahl anführt.
- Ein Klick auf einen Burggraben mit Soldaten, die Gräben zuschütten können, schüttet ihn weiterhin zu (der Befehl des Spiels). Zum Durchwaten auf den Boden hinter dem Graben klicken.
- Du kannst in einen Burggraben oder über ihn hinweg klicken. Eine Gruppe mit einem Fußsoldaten an der Spitze watet direkt dorthin; Ritter in dieser Gruppe können nicht folgen und bleiben stehen.
- „Burggraben-Befehle protokollieren“ (standardmäßig aus) schreibt jeden Schritt eines Burggraben-Befehls in ucp3.log, um zu sehen, wo er hängen bleibt.
- Ritter, berittene Bogenschützen, Belagerungsgeräte, Arbeiter und Tiere bleiben von Burggräben blockiert.
- Spieler und KI folgen denselben Regeln.
- **Tempo im Burggraben**: in % des Sumpftempos, standardmäßig 50 (doppelt so langsam wie im Sumpf). **Schwere Rüstung** (Pikeniere, Schwertkämpfer, arabische Schwertkämpfer, der Lord): standardmäßig 33 (dreimal so langsam). Gilt sobald ein Soldat ins Wasser tritt.
- Auch im eigenen Burggraben: führt ein Tor herum, waten Fußsoldaten nur, wenn der Weg durch ein Tor viel länger dauert, mit ihrem langsamen Tempo im Wasser gerechnet (Einstellung, standardmäßig mindestens 4-mal so lange).
- **KI greift Mauern durch Burggräben an**: Fußsoldaten der KI greifen Mauern aus einem vollen Burggraben heraus an. Ritter und Belagerungsgeräte brauchen weiter festen Boden. Ein Fußsoldat, der seinen Platz im Graben nicht erreicht, geht nicht verloren; der Platz wird eine Weile übersprungen.
