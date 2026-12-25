// The words, one block per language. How they are written is on `AskLexicon`.
//
// Adding to a block is safe when no common word of that language means
// something else: the bar `CapabilityRouter` sets for its English. After a
// change run `swift test --filter AskLanguage`, which asks every language the
// questions the app offers in it, a few typed ones, and some that have nothing
// to do with anybody's day.

extension AskLexicon {
    static let source: [String: String] = europe.merging(world) { first, _ in first }

    private static let europe: [String: String] = [
        // MARK: German
        "de": """
        cal=termin|termine|terminen|termins|meeting|meetings|kalender|kalenders|terminkalender|veranstaltung|veranstaltungen|verabredung|verabredungen|besprechung|besprechungen|ereignis|ereignisse|frei|beschäftigt|verplant|geplant|zeitplan|tagesplan|wochenplan|agenda|treffen|eingeplant|terminplan
        rem=erinnerung|erinnerungen|aufgabe|aufgaben|todo|todos|to do|to dos|to do liste|einkaufsliste|fällig|fällige|fälligen
        late=überfällig|überfällige|überfälligen|überfälliges
        sleep=schlaf|schlafe|schlafen|geschlafen|schlief|schlafdauer; move=schritt|schritte|schritten|gelaufen|gegangen|aktiv|aktivität|bewegt|bewegung|spaziert|schrittzahl
        heart=herzfrequenz|ruheherzfrequenz|puls|ruhepuls|herzschlag|ruhepulses; weight=gewicht|wiege|gewogen|!wie schwer bin ich|!wiege ich; gym=workout|workouts|training|trainings|trainiert|trainingseinheiten|sport gemacht
        myday=mein tag|meinen tag|meinem tag|mein heutiger tag|mein morgiger tag; myweek=meine woche|meiner woche
        on=was steht|steht|was liegt|was habe ich|was hab ich|habe ich etwas|habe ich was|hab ich was|was kommt|los|vor|ansteht
        mine=ich|mein|meine|meinen|meinem|meiner|meines|mir|mich
        ask=was|wann|wer|wen|wem|wo|woran|wohin|wie|warum|welche|welcher|welches|welchen|wieviel|wieviele|wie viel|wie viele|wie lange|wie weit|wie oft
        make=schreib|schreibe|schreiben|verfasse|erklär|erkläre|übersetze|übersetz|fasse|gedicht|geschichte|witz|rezept|email|mail|brief|aufsatz|code|ideen|tipps|empfiehl|hilf|kind|kinder|anfänger|besser|abnehmen|gewicht verlieren
        recall=der|die|das|den|dem|ein|eine|einen|mein|meine|meinen|diese|dieses
        count=ein/eine/einer/einem|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn|elf|zwölf
        hours=ein/eins|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn|elf|zwölf
        coming=nächsten|nächster|nächstes|nächste|nächstem|kommenden|kommende|übernächsten
        how=wie
        done=erinnerung … erstellt|erinnerung … hinzugefügt|termin … eingetragen
        fill=ist|sind|war|waren|bin|habe|hab|haben|hatte|steht|sieht|aus|an|es|da|etwas|irgendetwas|irgendwelche|alles|so|der|die|das|den|dem|des|ein|eine|einen|am|im|in|auf|für|von|und|zeig|zeige|sag|gibt|gut|stunden|anstehenden|zurückgelegt|gemacht|zu erledigen|liste|sonst|sonst noch|noch|noch etwas|erzähl|erzähle
        today=heute|heutige|heutigen|heutiger|heute morgen|heute früh; tonight=heute abend; tomorrow=morgen|morgige|morgigen; after=übermorgen
        week=woche|diese woche|dieser woche|wochenende|am wochenende|dieses wochenende; next=nächste woche|nächster woche|nächsten woche|kommende woche|kommenden woche
        past=gestern|letzte nacht|letzter nacht|vergangene nacht|vorgestern|letzte woche
        sun=sonntag|!sonntags; mon=montag|!montags; tue=dienstag|!dienstags; wed=mittwoch|!mittwochs; thu=donnerstag|!donnerstags; fri=freitag|!freitags; sat=samstag|!samstags|sonnabend
        at=um|gegen; h24=uhr; am=morgens|vormittags|früh|am morgen|am vormittag|in der früh; pm=nachmittags|am nachmittag|nachmittag; evening=abends|am abend|abend; night=nachts|in der nacht
        unsure=halb|viertel|mittag|mittags|mitternacht|später|nachher|nächsten monat|nächstes jahr
        every=jeden|jede; daily=jeden tag|täglich; workday=an werktagen|werktags|jeden werktag
        in=in; min=minute|minuten|min; hr=stunde|stunden|std; dy=tag|tagen|tage; wk=woche|wochen; one=einer|einem; half=in einer halben stunde; pre=am|an|für
        remind=erinnere mich daran {}|erinner mich daran {}|erinnere mich {} daran {}|erinner mich {} daran {}|erinnere mich {} an {}|erinner mich {} an {}|neue erinnerung {}|@erinnere mich {}|@erinner mich {}|~erinnere mich an {}|~erinner mich an {}
        event=füge {} zu meinem kalender hinzu|füge {} zu meinem kalender {} hinzu|füge {} meinem kalender hinzu|füge {} zum kalender hinzu|füge {} in meinen kalender ein|trage {} in meinen kalender ein|trag {} in meinen kalender ein|trage {} in den kalender ein|setze {} in meinen kalender|setz {} in meinen kalender|neuer termin {}
        tick=hake {} ab|hak {} ab|markiere {} als erledigt|markier {} als erledigt|{} abhaken|{} als erledigt markieren
        cueRemind=erinnere mich|erinner mich|neue erinnerung|stelle eine erinnerung|setze eine erinnerung|erstelle eine erinnerung|mich … erinnern|mich … daran erinnern; cueEvent=füge|trage|trag|eintragen|hinzufügen|erstelle einen termin|neuer termin; cueTick=abhaken|als erledigt|hake … ab
        glue=daran|dass|zu|an; no=wenn|falls|sonst|aber|sondern|statt; please=bitte
        claim=ich habe … hinzugefügt|ich habe … erstellt|ich habe … eingetragen|ich habe … gesetzt|ich habe … gespeichert|ich habe … eingerichtet|ich habe … abgehakt|!ich erinnere dich|!ich werde dich … erinnern
        """,

        // MARK: French
        "fr": """
        cal=rendez vous|rdv|réunion|réunions|événement|événements|évènement|évènements|agenda|calendrier|planning|emploi du temps|prévu|prévue|prévus|programme|libre|disponible|occupé|occupée|planifié|programmé
        rem=rappel|rappels|tâche|tâches|à faire|échéance|échéances|échéant|liste de courses|à rendre|dû|due|dus|dues
        late=en retard|retard|dépassé|dépassée|dépassés|dépassées|échéance dépassée|en souffrance
        sleep=!j ai dormi|dormi|sommeil|dormais; move=pas|marché|marche|parcouru|actif|active|activité|bougé|kilomètres|marchés|nombre de pas
        heart=fréquence cardiaque|rythme cardiaque|pouls|battements; weight=poids|!je pèse|pèse; gym=entraînement|entraînements|séance|séances|entraîné|entraînée|exercices|séance de sport|séances d entraînement|fait de l exercice|de l exercice|exercice|sport
        myday=ma journée|mon programme; myweek=ma semaine
        on=qu est ce que j ai|qu est ce qui m attend|qu ai je|qu y a t il|quoi de prévu|j ai quoi|quoi|que se passe t il|y a t il quelque chose|qu est ce qu il y a|ai je quelque chose|est ce que j ai quelque chose|qu est ce qui se passe|quoi d autre|qu y a t il d autre|qu ai je d autre|qu est ce que j ai d autre
        mine=je|j|mon|ma|mes|moi|me|m|ai je|suis je
        ask=quand|qui|où|comment|pourquoi|quel|quelle|quels|quelles|combien|qu est ce que|qu est ce qui|est ce que|lequel
        make=écris|écrire|rédige|explique|traduis|traduire|raconte|résume|poème|histoire|blague|recette|mail|email|e mail|lettre|code|idées|conseils|recommande|aide|enfant|enfants|débutants|mieux|adulte|perdre du poids|maigrir
        recall=le|la|les|l|un|une|des|mon|ma|mes|ce|cette|ces
        count=un/une|deux|trois|quatre|cinq|six|sept|huit|neuf|dix|onze|douze
        hours=une|deux|trois|quatre|cinq|six|sept|huit|neuf|dix|onze|douze
        coming=prochain|prochaine
        how=comment
        done=rappel … ajouté|rappel … créé|événement … ajouté
        fill=est|sont|suis|était|ai|as|a|ont|ce|c|cette|que|qu|de|d|du|des|le|la|l|les|un|une|en|au|aux|à|pour|sur|dans|et|il|elle|y|t|quelque chose|choses|chose|bien|heures|montre|affiche|liste|dois|faire|fait|faites|effectués|ressemble|se|présente|quoi|nombre|au repos|repos|mal|bon|bonne|d autre|autre|autres|encore|d autres
        today=aujourd hui|ce matin|cet après midi; tonight=ce soir; tomorrow=demain; after=après demain; week=semaine|cette semaine|ce week end|week end; next=semaine prochaine|la semaine prochaine|semaine suivante
        past=hier|cette nuit|la nuit dernière|nuit dernière|la nuit passée|semaine dernière|hier soir
        sun=dimanche|!dimanches; mon=lundi|!lundis; tue=mardi|!mardis; wed=mercredi|!mercredis; thu=jeudi|!jeudis; fri=vendredi|!vendredis; sat=samedi|!samedis
        at=à|vers; h24=h|heures|heure; am=du matin|le matin|matin; pm=de l après midi|l après midi|après midi; evening=du soir|le soir|soir; night=de la nuit
        unsure=midi|minuit|demie|quart|plus tard|mois prochain
        every=tous les|chaque|toutes les; daily=tous les jours|chaque jour|quotidiennement; workday=en semaine|tous les jours ouvrés|les jours ouvrés
        in=dans|d ici; min=minute|minutes|min|mn; hr=heure|heures|h; dy=jour|jours; wk=semaine|semaines; one=une|un; half=dans une demi heure; pre=le|ce|pour
        remind=rappelle moi de {}|rappelle moi d {}|rappelle moi que {}|rappelez moi de {}|rappelez moi d {}|ajoute un rappel pour {}|ajoute un rappel {}|crée un rappel pour {}|crée un rappel {}|nouveau rappel {}|@rappelle moi {}|@rappelez moi {}
        event=ajoute {} à mon calendrier {}|ajoute {} à mon calendrier|ajoute {} à mon agenda {}|ajoute {} à mon agenda|ajoutez {} à mon calendrier {}|ajoutez {} à mon calendrier|ajoute {} au calendrier {}|ajoute {} au calendrier|ajoute {} dans mon calendrier|mets {} dans mon calendrier {}|mets {} dans mon calendrier|mets {} dans mon agenda|nouvel événement {}
        tick=coche {}|cochez {}|marque {} comme terminé|marque {} comme fait|marquez {} comme terminé|marquez {} comme fait|marque {} comme terminée|marque {} comme effectué
        cueRemind=rappelle moi|rappelez moi|me rappeler|ajoute un rappel|crée un rappel|nouveau rappel; cueEvent=ajoute|ajoutez|ajouter|mets|nouvel événement; cueTick=comme terminé|comme fait|comme terminée|comme effectué
        glue=de|d|que|pour; no=si|sauf|mais|sinon|plutôt|au lieu; please=s il te plaît|s il vous plaît|stp|svp|est ce que tu peux|peux tu|pouvez vous|tu peux
        claim=j ai ajouté|j ai créé|j ai programmé|j ai enregistré|j ai mis|j ai coché|!je te rappellerai|!je vous rappellerai|!je vais vous rappeler
        """,

        // MARK: Spanish
        "es": """
        cal=cita|citas|reunión|reuniones|evento|eventos|calendario|agenda|horario|planeado|programado|previsto|compromisos|libre|ocupado|ocupada|disponible
        rem=recordatorio|recordatorios|tarea|tareas|pendiente|pendientes|vence|vencen|por hacer|lista de la compra|lista de compras|se debe|se deben|debe entregarse
        late=vencido|vencida|vencidos|vencidas|atrasado|atrasada|atrasados|atrasadas|retrasado|retrasadas|con retraso|atrasos
        sleep=!dormí|!he dormido|dormido|sueño|dormir; move=paso|pasos|!caminé|!he caminado|caminado|!anduve|andado|activo|activa|actividad|recorrido|!recorrí|recuento de pasos|!caminé|he caminado|!anduve
        heart=frecuencia cardíaca|frecuencia cardiaca|ritmo cardíaco|pulso|pulsaciones; weight=!peso|pesado; gym=entrenamiento|entrenamientos|!entrené|entreno|entrenos|ejercicio|ejercicios|!entrené|entrenado
        myday=mi día; myweek=mi semana
        on=qué tengo|tengo algo|qué hay|hay algo|qué me espera|qué toca|qué pasa|tengo|qué más hay|qué más tengo
        mine=yo|mi|mis|me|mí|tengo|he|estoy|fui|estuve|hice|di
        ask=cuándo|quién|quiénes|dónde|cómo|cuál|cuáles|cuánto|cuánta|cuántos|cuántas|por qué
        make=escribe|escribir|redacta|explica|traduce|cuenta|cuéntame|resume|poema|historia|chiste|receta|correo|email|carta|código|ideas|consejos|recomienda|ayuda|ayúdame|niño|niños|principiantes|mejor|adulto|elefante|bajar de peso|perder peso|adelgazar
        recall=el|la|los|las|lo|un|una|unos|mi|mis|ese|esa
        count=un/una|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce
        hours=una|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce
        coming=próximo|próxima|que viene
        how=cómo
        done=recordatorio … añadido|recordatorio … creado|evento … añadido
        fill=es|son|está|están|fue|era|he|ha|hay|que|qué|de|del|el|la|los|las|un|una|en|a|al|para|por|y|o|algo|alguna|alguno|algún|algunos|bien|horas|muestra|muéstrame|enséñame|dime|lista|hacer|hecho|dado|programada|planificado|cosas|anoche no|número|reposo|en reposo|tal|se|ve|mucho|noche|más|otra|otras|otros|además|otra cosa
        today=hoy|esta mañana|de hoy; tonight=esta noche; tomorrow=mañana|mañana mismo; after=pasado mañana; week=semana|esta semana|fin de semana|este fin de semana; next=próxima semana|la próxima semana|semana que viene|la semana que viene|semana próxima
        past=ayer|anoche|la noche pasada|última noche|la última noche|semana pasada
        sun=domingo|!domingos; mon=lunes|!los lunes; tue=martes|!los martes; wed=miércoles|!los miércoles; thu=jueves|!los jueves; fri=viernes|!los viernes; sat=sábado|!sábados
        at=a las|a la|sobre las; h24=h|horas; am=de la mañana|por la mañana|am|a m|de la madrugada; pm=de la tarde|por la tarde|pm|p m|tarde; evening=de la noche|por la noche|noche; night=
        unsure=mediodía|medianoche|media|cuarto|más tarde|luego|próximo mes
        every=todos los|cada; daily=todos los días|cada día|a diario|diariamente; workday=entre semana|días laborables|los días laborables
        in=en|dentro de; min=minuto|minutos|min; hr=hora|horas; dy=día|días; wk=semana|semanas; one=una|un; half=en media hora|dentro de media hora; pre=el|este|para el|para
        remind=recuérdame que {}|añade un recordatorio para {}|añade un recordatorio {}|crea un recordatorio para {}|crea un recordatorio {}|pon un recordatorio para {}|pon un recordatorio {}|nuevo recordatorio {}|@recuérdame {}|@recuerdame {}|@recuérdeme {}
        event=añade {} a mi calendario {}|añade {} a mi calendario|agrega {} a mi calendario {}|agrega {} a mi calendario|añade {} al calendario {}|añade {} al calendario|agrega {} al calendario|pon {} en mi calendario {}|pon {} en mi calendario|añade {} a mi agenda|añadir {} a mi calendario {}|añadir {} a mi calendario|agregar {} a mi calendario {}|nuevo evento {}
        tick=marca como completado {}|marca como completada {}|marca como hecho {}|marca {} como completado|marca {} como completada|marca {} como hecho|marca {} como hecha|marca {} como realizado|marque {} como hecho|marcar {} como hecho
        cueRemind=recuérdame|recuerdame|recuérdeme|recordarme|añade un recordatorio|crea un recordatorio|pon un recordatorio|nuevo recordatorio; cueEvent=añade|agrega|agregar|añadir|pon|nuevo evento|prográmame|programa una|programa un; cueTick=como hecho|como completado|como hecha|como completada|como realizado
        glue=que|de; no=si|salvo|pero|sino|en vez; please=por favor
        claim=he añadido|he agregado|he creado|he programado|he guardado|he marcado|añadí|agregué|creé|programé|!te recordaré|!te lo recordaré
        """,

        // MARK: Italian
        "it": """
        cal=appuntamento|appuntamenti|riunione|riunioni|evento|eventi|calendario|agenda|impegno|impegni|programma|programmi|in programma|previsto|libero|libera|occupato|occupata|impegnato|impegnata|incontro|incontri|pianificato|in agenda|programmato
        rem=promemoria|attività da fare|compito|compiti|scadenza|scadenze|scade|scadono|da fare|cose da fare|lista della spesa|in scadenza|dovuto|dovuta
        late=scaduto|scaduta|scaduti|scadute|in ritardo|arretrati
        sleep=!ho dormito|dormito|sonno|dormire; move=passo|passi|!ho camminato|camminato|attivo|attiva|percorso|movimento|attività|numero di passi
        heart=frequenza cardiaca|battito|battito cardiaco|pulsazioni|battiti|polso|battito del polso|!mio polso; weight=!peso|pesato; gym=allenamento|allenamenti|!mi sono allenato|!mi sono allenata|esercizi|allenato|allenata|esercizio
        myday=la mia giornata|mia giornata|mio giorno|il mio giorno; myweek=la mia settimana|mia settimana
        on=cosa ho|che cosa ho|che ho|cosa c è|che cosa c è|cosa mi aspetta|ho qualcosa|c è qualcosa|ho|cosa prevede|cos altro ho|che altro ho|cos altro c è
        mine=io|mio|mia|miei|mie|mi|ho|sono|sono stato|sono stata
        ask=quando|chi|dove|come|perché|quale|quali|quanto|quanta|quanti|quante|cosa|che cosa
        make=scrivi|scrivere|spiega|traduci|racconta|raccontami|riassumi|poesia|storia|barzelletta|ricetta|email|mail|lettera|codice|idee|consigli|consiglia|consigliami|aiutami|bambino|bambini|principianti|meglio|adulto|elefante|frase|frasi|testo|tabella|equazione|paragrafo|perdere peso|dimagrire
        recall=il|lo|la|i|gli|le|l|un|una|uno|mio|mia
        count=un/una/uno|due|tre|quattro|cinque|sei|sette|otto|nove|dieci|undici|dodici
        hours=una|due|tre|quattro|cinque|sei|sette|otto|nove|dieci|undici|dodici
        coming=prossimo|prossima
        how=come
        done=promemoria … aggiunto|promemoria … impostato|evento … aggiunto
        fill=è|c|ci|sono|era|erano|ho|ha|hai|che|di|del|della|dei|delle|il|lo|la|l|i|gli|le|un|una|uno|in|nel|nella|a|al|alla|per|su|sul|sulla|mio|e|qualcosa|qualche|bene|ore|mostra|mostrami|dimmi|elenco|fare|fatto|fatti|stato|stata|com|si|presenta|a riposo|riposo|notte|delle ore|programmato|altro|altri|altre|ancora|c altro
        today=oggi|di oggi|stamattina|stamani|questa mattina; tonight=stasera|questa sera|stanotte; tomorrow=domani|di domani; after=dopodomani; week=settimana|questa settimana|fine settimana|weekend|questo weekend; next=prossima settimana|la prossima settimana|settimana prossima|la settimana prossima
        past=ieri|la scorsa notte|scorsa notte|la notte scorsa|notte scorsa|ieri sera|settimana scorsa|ieri notte
        sun=domenica|!domeniche; mon=lunedì; tue=martedì; wed=mercoledì; thu=giovedì; fri=venerdì; sat=sabato|!sabati
        at=alle ore|alle|all|verso le|ore; h24=h; am=di mattina|del mattino|la mattina|mattina; pm=del pomeriggio|di pomeriggio|pomeriggio; evening=di sera|la sera|sera; night=di notte
        unsure=mezzogiorno|mezzanotte|mezza|mezzo|un quarto|più tardi|dopo pranzo|dopo cena|mese prossimo
        every=ogni|tutti i|tutte le; daily=ogni giorno|tutti i giorni|quotidianamente; workday=nei giorni feriali|ogni giorno feriale|dal lunedì al venerdì
        in=tra|fra|in; min=minuto|minuti|min; hr=ora|ore; dy=giorno|giorni; wk=settimana|settimane; one=un|una; half=tra mezz ora|fra mezz ora|tra mezzora; pre=di|il|per
        remind=ricordami di {}|ricordami che {}|aggiungi un promemoria per {}|aggiungi un promemoria {}|crea un promemoria per {}|crea un promemoria {}|nuovo promemoria {}|@ricordami {}|@ricordamelo {}
        event=aggiungi {} al mio calendario {}|aggiungi {} al mio calendario|aggiungi {} al calendario {}|aggiungi {} al calendario|aggiungere {} al mio calendario {}|metti {} nel mio calendario {}|metti {} nel mio calendario|metti {} in calendario {}|metti {} in calendario|aggiungi {} alla mia agenda|nuovo evento {}
        tick=segna {} come completato|segna {} come fatto|segna {} come completata|segna {} come fatta|segna come completato {}|contrassegna {} come completato|contrassegna {} come fatto|contrassegnare {} come fatto|?completa {}
        cueRemind=ricordami|ricordarmi|aggiungi un promemoria|crea un promemoria|nuovo promemoria; cueEvent=aggiungi|aggiungere|metti|nuovo evento; cueTick=come completato|come fatto|come completata|come fatta
        glue=di|che|per; no=se|tranne|ma|altrimenti|invece; please=per favore|per piacere
        claim=ho aggiunto|ho creato|ho impostato|ho programmato|ho salvato|ho completato|ho segnato|!ti ricorderò|!te lo ricorderò
        """,

        // MARK: Portuguese (Brazil)
        "pt-BR": """
        cal=compromisso|compromissos|reunião|reuniões|evento|eventos|calendário|agenda|agendado|programado|programação|marcado|planejado|previsto|livre|ocupado|ocupada|consulta|consultas|horário
        rem=lembrete|lembretes|tarefa|tarefas|pendente|pendentes|vence|vencem|a fazer|afazeres|lista de tarefas|lista de compras|devido|devida|devidos|devidas
        late=atrasado|atrasada|atrasados|atrasadas|em atraso|vencido|vencida|vencidos|vencidas
        sleep=!dormi|dormido|sono|dormir|!dormi; move=passo|passos|!caminhei|!andei|ativo|ativa|atividade|percorri|!percorri|caminhada|!caminhei|!andei|contagem de passos
        heart=frequência cardíaca|batimentos cardíacos|batimentos|batimento|pulso|pulsação; weight=!peso|meu peso; gym=treino|treinos|!treinei|exercício|exercícios|!treinei|!exercitei|!me exercitei|!malhei
        myday=meu dia; myweek=minha semana
        on=o que tenho|o que eu tenho|que tenho|tenho algo|tenho alguma coisa|tem algo|o que há|o que tem|o que me espera|tenho|o que está|o que mais tenho|o que mais tem
        mine=eu|meu|minha|meus|minhas|me|mim|tenho|estou|fui|estive|dei|fiz
        ask=quando|quem|onde|como|por que|qual|quais|quanto|quanta|quantos|quantas
        make=escreva|escrever|redija|explique|traduza|conte|resuma|poema|história|piada|receita|email|e mail|carta|código|ideias|dicas|recomende|ajude|ajuda|criança|iniciantes|melhor|adulto|elefante|frase|frases|texto|tabela|equação|parágrafo|perder peso|emagrecer
        recall=o|a|os|as|um|uma|meu|minha
        count=um/uma|dois/duas|três|quatro|cinco|seis|sete|oito|nove|dez|onze|doze
        hours=uma|duas|três|quatro|cinco|seis|sete|oito|nove|dez|onze|doze
        coming=próximo|próxima|que vem
        how=como
        done=lembrete … adicionado|lembrete … criado|evento … adicionado
        fill=é|são|está|estão|foi|era|há|tem|tenho|que|o|a|os|as|de|do|da|dos|das|um|uma|em|no|na|nos|nas|para|pra|e|ou|algo|alguma|algum|alguns|coisa|bem|horas|mostre|mostrar|diga|lista|fazer|feito|programado|número|em repouso|repouso|noite|muito|se|parece|meu|já|eu|à|às|mais|outro|outros|outra|outras
        today=hoje|de hoje|hoje de manhã|hoje cedo; tonight=hoje à noite|esta noite; tomorrow=amanhã|de amanhã; after=depois de amanhã; week=semana|esta semana|nesta semana|essa semana|fim de semana|este fim de semana; next=próxima semana|na próxima semana|semana que vem|na semana que vem
        past=ontem|ontem à noite|noite passada|na noite passada|última noite|semana passada|na última noite
        sun=domingo|!domingos; mon=segunda|segunda feira|!segundas; tue=terça|terça feira|!terças|!terças feiras; wed=quarta|quarta feira|!quartas; thu=quinta|quinta feira|!quintas; fri=sexta|sexta feira|!sextas; sat=sábado|!sábados
        at=às|as|à|por volta das; h24=h|horas|hrs; am=da manhã|de manhã|da madrugada; pm=da tarde|de tarde|à tarde; evening=da noite|à noite|de noite; night=
        name=café da manhã; unsure=meio dia|meia noite|e meia|meia|quinze para|mais tarde|depois do almoço|próximo mês|mês que vem
        every=toda|todo|todas as|todos os|cada; daily=todo dia|todos os dias|diariamente; workday=dias úteis|todo dia útil|durante a semana
        in=em|daqui a|dentro de; min=minuto|minutos|min; hr=hora|horas; dy=dia|dias; wk=semana|semanas; one=uma|um; half=em meia hora|daqui a meia hora; pre=na|no|para
        remind=lembre me de {}|lembre me que {}|me lembre de {}|me lembre que {}|me lembra de {}|adicione um lembrete para {}|adicione um lembrete {}|crie um lembrete para {}|crie um lembrete {}|novo lembrete {}|@lembre me {}|@me lembre {}|@me lembra {}
        event=adicione {} ao meu calendário {}|adicione {} ao meu calendário|adicione {} à minha agenda {}|adicione {} à minha agenda|adicionar {} ao meu calendário {}|adicione {} ao calendário {}|adicione {} ao calendário|coloque {} no meu calendário {}|coloque {} no meu calendário|coloque {} na minha agenda|novo evento {}
        tick=marque {} como concluído|marque {} como concluída|marque {} como feito|marque {} como feita|marcar {} como feito|marque como concluído {}|marque como concluída {}|?conclua {}
        cueRemind=lembre me|me lembre|me lembra|me lembrar|adicione um lembrete|crie um lembrete|novo lembrete; cueEvent=adicione|adicionar|coloque|agende|novo evento; cueTick=como concluído|como feito|como concluída|como feita
        glue=de|que|para; no=se|exceto|mas|senão|em vez; please=por favor
        claim=adicionei|criei|agendei|programei|salvei|marquei|defini|!vou te lembrar|!vou lembrar você|!lembrarei você|!eu vou lembrar
        """,

        // MARK: Portuguese (Portugal)
        "pt-PT": """
        cal=compromisso|compromissos|reunião|reuniões|evento|eventos|calendário|agenda|agendado|programado|programação|marcado|marcada|planeado|previsto|livre|ocupado|ocupada|consulta|consultas|horário|marcações
        rem=lembrete|lembretes|tarefa|tarefas|pendente|pendentes|vence|vencem|a fazer|afazeres|para fazer|lista de tarefas|lista de compras|prazo|termina o prazo|o que é para|o que mais é para|que é para|devido|devida|devidos|devidas
        late=atrasado|atrasada|atrasados|atrasadas|em atraso|vencido|vencida|vencidos|vencidas
        sleep=!dormi|dormido|sono|dormir|!dormi; move=passo|passos|!caminhei|!andei|ativo|ativa|atividade|!percorri|caminhada|!caminhei|!andei|contagem de passos
        heart=frequência cardíaca|batimentos cardíacos|batimentos|batimento|pulsação|pulso|pulsações; weight=!peso|meu peso|peso; gym=treino|treinos|!treinei|exercício|exercícios|!treinei|!exercitei
        myday=meu dia; myweek=minha semana
        on=o que tenho|o que eu tenho|que tenho|tenho algo|tenho alguma coisa|há algo|o que há|o que tem|o que me espera|tenho|o que está|o que mais tenho
        mine=eu|meu|minha|meus|minhas|me|mim|tenho|estou|fui|estive|dei|fiz
        ask=quando|quem|onde|como|por que|porque|qual|quais|quanto|quanta|quantos|quantas
        make=escreva|escreve|escrever|redija|explique|explica|traduza|traduz|conte|conta|resuma|resume|poema|história|piada|anedota|receita|email|e mail|carta|código|ideias|dicas|sugestões|recomende|recomenda|ajude|ajuda|criança|principiantes|melhor|adulto|elefante|perder peso|emagrecer
        recall=o|a|os|as|um|uma|meu|minha
        count=um/uma|dois/duas|três|quatro|cinco|seis|sete|oito|nove|dez|onze|doze
        hours=uma|duas|três|quatro|cinco|seis|sete|oito|nove|dez|onze|doze
        coming=próximo|próxima|que vem
        how=como
        done=lembrete … adicionado|lembrete … criado|evento … adicionado
        fill=é|são|está|estão|foi|era|há|tem|tenho|que|o|a|os|as|de|do|da|dos|das|um|uma|em|no|na|nos|nas|para|e|ou|algo|alguma|algum|alguns|coisa|bem|horas|mostre|mostra|mostrar|diga|lista|fazer|feito|número|em repouso|repouso|noite|muito|se|parece|já|eu|à|às|mais|outro|outros|outra|outras
        today=hoje|de hoje|hoje de manhã|esta manhã; tonight=hoje à noite|esta noite|logo à noite; tomorrow=amanhã|de amanhã; after=depois de amanhã; week=semana|esta semana|nesta semana|fim de semana|este fim de semana; next=próxima semana|na próxima semana|semana que vem|para a semana
        past=ontem|ontem à noite|noite passada|na noite passada|última noite|semana passada|a noite passada
        sun=domingo|!domingos; mon=segunda|segunda feira|!segundas; tue=terça|terça feira|!terças|!terças feiras; wed=quarta|quarta feira|!quartas; thu=quinta|quinta feira|!quintas; fri=sexta|sexta feira|!sextas; sat=sábado|!sábados
        at=às|as|à|pelas|por volta das; h24=h|horas; am=da manhã|de manhã|da madrugada; pm=da tarde|de tarde|à tarde; evening=da noite|à noite; night=
        unsure=meio dia|meia noite|e meia|meia|um quarto|mais tarde|depois do almoço|próximo mês|mês que vem
        every=toda|todo|todas as|todos os|cada; daily=todos os dias|todo o dia|diariamente|cada dia; workday=dias úteis|nos dias úteis|durante a semana
        in=em|daqui a|dentro de; min=minuto|minutos|min; hr=hora|horas; dy=dia|dias; wk=semana|semanas; one=uma|um; half=em meia hora|daqui a meia hora|dentro de meia hora; pre=na|no|para|em
        remind=lembre me de {}|lembre me que {}|lembra me de {}|lembra me que {}|adicione um lembrete para {}|adicione um lembrete {}|adiciona um lembrete para {}|adiciona um lembrete {}|crie um lembrete para {}|crie um lembrete {}|cria um lembrete {}|novo lembrete {}|@lembre me {}|@lembra me {}
        event=adicione {} ao meu calendário {}|adicione {} ao meu calendário|adiciona {} ao meu calendário {}|adiciona {} ao meu calendário|adicionar {} ao meu calendário {}|adicione {} ao calendário {}|adicione {} ao calendário|coloque {} no meu calendário|põe {} no meu calendário|novo evento {}
        tick=marque como concluído {}|marque como concluída {}|marque {} como concluído|marque {} como concluída|marca {} como concluído|marca {} como concluída|marque {} como feito|marca {} como feito|marcar {} como feito|marcar {} como concluído
        cueRemind=lembre me|lembra me|lembrar me|adicione um lembrete|adiciona um lembrete|crie um lembrete|novo lembrete; cueEvent=adicione|adiciona|adicionar|coloque|agende|novo evento; cueTick=como concluído|como feito|como concluída|como feita
        glue=de|que|para; no=se|exceto|mas|senão|em vez; please=por favor|se faz favor
        claim=adicionei|criei|agendei|programei|guardei|marquei|defini|!vou lembrá lo|!vou lembrar|!lembrarei
        """,

        // MARK: Catalan
        "ca": """
        cal=cita|cites|reunió|reunions|esdeveniment|esdeveniments|calendari|agenda|horari|previst|programat|planificat|compromisos|lliure|ocupat|ocupada|planejat
        rem=recordatori|recordatoris|tasca|tasques|pendent|pendents|venç|vencen|per fer|llista de la compra
        late=vençut|vençuda|vençuts|vençudes|endarrerit|endarrerits|endarrerides|amb retard|retard|fora de termini
        sleep=!he dormit|dormit|son|!vaig dormir|!he dormit; move=pas|passos|passes|!he caminat|caminat|actiu|activa|activitat|!vaig caminar|recompte de passos|!he caminat|he fet
        heart=freqüència cardíaca|ritme cardíac|pols|pulsacions; weight=!peso|pes|peso; gym=entrenament|entrenaments|!he entrenat|exercicis|exercici|m he entrenat|he entrenat
        myday=el meu dia|meu dia; myweek=la meva setmana|meva setmana
        on=què tinc|tinc alguna cosa|tinc res|què hi ha|hi ha res|què m espera|tinc
        mine=jo|meu|meva|meus|meves|em|m|tinc|he|estic|vaig
        ask=quan|qui|on|com|per què|quin|quina|quins|quines|quant|quanta|quants|quantes
        make=escriu|escriure|redacta|explica|tradueix|resumeix|poema|història|acudit|recepta|correu|carta|codi|idees|consells|recomana|ajuda|nen|nens|millor|adult|perdre pes|aprimar me
        recall=el|la|els|les|l|un|una
        count=un/una|dos/dues|tres|quatre|cinc|sis|set|vuit|nou|deu|onze|dotze
        hours=una|dues|tres|quatre|cinc|sis|set|vuit|nou|deu|onze|dotze
        coming=proper|propera|vinent|que ve
        how=com
        done=recordatori … afegit|esdeveniment … afegit
        fill=és|són|està|he|ha|hi|que|què|de|d|del|el|la|l|els|les|un|una|en|a|al|per|i|o|alguna|cosa|res|bé|hores|mostra|mostra m|digues|llista|fer|fet|nit|repòs|en repòs|avui no|tal|anat|més|altres|altra
        today=avui|d avui|aquest matí; tonight=aquest vespre|aquesta nit|avui a la nit; tomorrow=demà|de demà; after=demà passat|passat demà; week=setmana|aquesta setmana|cap de setmana|aquest cap de setmana; next=setmana que ve|la setmana que ve|setmana vinent|pròxima setmana|la pròxima setmana
        past=ahir|anit|ahir a la nit|aquesta nit passada|la nit passada|nit passada|setmana passada
        sun=diumenge|!diumenges; mon=dilluns; tue=dimarts; wed=dimecres; thu=dijous; fri=divendres; sat=dissabte|!dissabtes
        at=a les|a la|cap a les; h24=h|hores; am=del matí|al matí|de la matinada; pm=de la tarda|a la tarda; evening=del vespre|al vespre|de la nit; night=
        unsure=migdia|mitjanit|dos quarts|un quart|tres quarts|més tard|després|mes que ve|pròxim|pròxima
        every=cada|tots els; daily=cada dia|tots els dies|diàriament; workday=els dies feiners|cada dia feiner|entre setmana
        in=d aquí a|en|en els propers; min=minut|minuts|min; hr=hora|hores; dy=dia|dies; wk=setmana|setmanes; one=una|un; half=d aquí a mitja hora; pre=el|per al|per a
        remind=recorda m de {}|recorda m que {}|recorda’m de {}|afegeix un recordatori per a {}|afegeix un recordatori {}|crea un recordatori {}|nou recordatori {}|@recorda m {}
        event=afegeix {} al meu calendari {}|afegeix {} al meu calendari|afegeix {} al calendari {}|afegeix {} al calendari|posa {} al meu calendari {}|posa {} al meu calendari|nou esdeveniment {}
        tick=marca {} com a completat|marca {} com a completada|marca {} com a fet|marca {} com a feta|marca com a completat {}
        cueRemind=recorda m|recordar me|afegeix un recordatori|crea un recordatori|nou recordatori; cueEvent=afegeix|posa|nou esdeveniment; cueTick=com a completat|com a fet|com a completada|com a feta
        glue=de|d|que; no=si|excepte|però|sinó|en lloc; please=si us plau|sisplau
        claim=he afegit|he creat|he programat|he desat|he marcat|!t ho recordaré|!et recordaré
        """,

        // MARK: Dutch
        "nl": """
        cal=afspraak|afspraken|vergadering|vergaderingen|agenda|kalender|evenement|evenementen|meeting|meetings|schema|rooster|gepland|vrij|bezet|druk|planning|eventen|ingepland|agendapunten
        rem=herinnering|herinneringen|taak|taken|te doen|takenlijst|todo|to do|boodschappenlijst|deadline|deadlines|gedaan worden|verschuldigd|te betalen
        late=te laat|achterstallig|achterstallige|over tijd|verlopen
        sleep=geslapen|slaap|sliep|slapen; move=stap|stappen|gelopen|gewandeld|actief|activiteit|bewogen|staptelling|aantal stappen|stappenteller
        heart=hartslag|rusthartslag|polsslag; weight=gewicht|weeg|gewogen; gym=training|trainingen|workout|workouts|getraind|geoefend|gesport|gesportte|sportte|trainde
        myday=mijn dag; myweek=mijn week
        on=wat heb ik|heb ik iets|wat staat er|staat er iets|staat er|wat is er|wat ga ik doen|wat komt er
        mine=ik|mijn|me|mij|m n
        ask=wat|wanneer|wie|waar|hoe|waarom|welke|welk|hoeveel|hoe lang|hoe ver|hoe laat
        make=schrijf|schrijven|leg|vertaal|samenvatting|vat|gedicht|verhaal|grap|recept|mail|e mail|email|brief|code|ideeën|tips|raad|help|kind|kinderen|beginners|beter|volwassene|olifant|afvallen|gewicht verliezen
        recall=de|het|een|mijn|dat|die
        count=een|twee|drie|vier|vijf|zes|zeven|acht|negen|tien|elf|twaalf
        hours=een|twee|drie|vier|vijf|zes|zeven|acht|negen|tien|elf|twaalf
        coming=volgende|volgend|komende|aanstaande
        how=hoe
        done=herinnering … toegevoegd|herinnering … ingesteld|afspraak … toegevoegd
        fill=is|zijn|was|ben|heb|heeft|er|het|de|een|op|in|voor|van|aan|en|iets|goed|uur|uren|laat|zien|toon|zeg|lijst|moet|doen|gedaan|gezet|die|dit|deze|dat|mijn|te|uit|ziet|eruit|allemaal|nog|gehad|afgelopen|nog meer|meer|verder|anders|worden|vertel|vertel me
        today=vandaag|vanmorgen|vanochtend|vanmiddag; tonight=vanavond|vannacht; tomorrow=morgen; after=overmorgen; week=week|deze week|weekend|dit weekend; next=volgende week|komende week|volgende weekse
        past=gisteren|vannacht|afgelopen nacht|gisternacht|vorige nacht|gisteravond|vorige week
        sun=zondag|!zondagen; mon=maandag|!maandags; tue=dinsdag|!dinsdags; wed=woensdag|!woensdags; thu=donderdag|!donderdags; fri=vrijdag|!vrijdags; sat=zaterdag|!zaterdags
        at=om|rond; h24=uur; am=s ochtends|s morgens|in de ochtend|ochtend; pm=s middags|in de middag|middag; evening=s avonds|in de avond|avond; night=s nachts
        unsure=half|kwart|twaalf uur s middags|middernacht|later|straks|volgende maand
        every=elke|iedere|elk|ieder; daily=elke dag|iedere dag|dagelijks; workday=doordeweeks|elke werkdag|op werkdagen
        in=over|binnen; min=minuut|minuten|min; hr=uur|uren; dy=dag|dagen; wk=week|weken; one=een; half=over een half uur; pre=op|aan|voor
        remind=herinner me eraan om {}|herinner mij eraan om {}|herinner me eraan dat {}|herinner me eraan {}|herinner mij eraan {}|herinner me er {} aan om {}|herinner me {} eraan om {}|herinner me {} aan {}|herinner me om {}|voeg een herinnering toe {}|maak een herinnering {}|nieuwe herinnering {}|@herinner me {}|@herinner mij {}|~herinner me aan {}|~herinner mij aan {}
        event=zet {} in mijn agenda {}|zet {} in mijn agenda|zet {} in de agenda {}|zet {} in de agenda|zet {} in mijn kalender {}|voeg {} toe aan mijn agenda {}|voeg {} toe aan mijn agenda|voeg {} toe aan mijn kalender {}|voeg {} toe aan mijn kalender|voeg {} toe aan de agenda|voeg {} aan mijn agenda toe|voeg {} aan mijn kalender toe|nieuwe afspraak {}
        tick=vink {} af|markeer {} als voltooid|markeer {} als gedaan|markeer {} als klaar|{} afvinken
        cueRemind=herinner me|herinner mij|voeg een herinnering|maak een herinnering|nieuwe herinnering|me … herinneren|mij … herinneren; cueEvent=zet|voeg|toevoegen|nieuwe afspraak|plan een|plan mijn; cueTick=afvinken|als voltooid|als gedaan|vink … af|als klaar
        glue=eraan|om|dat|te; no=als|tenzij|maar|anders|in plaats; please=alsjeblieft|alstublieft|aub
        claim=ik heb … toegevoegd|ik heb … aangemaakt|ik heb … ingesteld|ik heb … gezet|ik heb … opgeslagen|ik heb … afgevinkt|!ik herinner je|!ik zal je … herinneren
        """,

        // MARK: Danish
        "da": """
        cal=aftale|aftaler|møde|møder|begivenhed|begivenheder|kalender|kalenderen|planlagt|program|skema|optaget|ledig|fri|travlt|plan|planer|tidsplan|tidsplanen|arrangement|arrangementer|travl|skemalagt|aftalen
        rem=påmindelse|påmindelser|opgave|opgaver|forfalder|to do|todo|to do liste|indkøbsliste|huskeliste|deadline|at gøre|betales|betale
        late=overskredet|overskredne|forfalden|forfaldne|forfaldent|forsinket|forsinkede|for sent|forfaldet
        sleep=sovet|sov|søvn|sove; move=skridt|gået|gik|gåtur|aktiv|aktivitet|bevæget|skridtantal|skridttæller
        heart=puls|hvilepuls|hjerterytme|pulsen|hjertefrekvens|hvilehjertefrekvens|hjertefrekvens*|pulsering|hjerteslag; weight=vægt|vejer|vejet; gym=træning|træninger|trænet|træningspas|workout|workouts|træningsøvelser|øvelser|trænede|motionerede|motioneret
        myday=min dag; myweek=min uge
        on=hvad har jeg|har jeg noget|hvad sker der|sker der noget|hvad er der|er der noget|hvad skal jeg|hvad står der|hvad venter|hvad sker der ellers|hvad mere har jeg|hvad har jeg ellers
        mine=jeg|min|mit|mine|mig
        ask=hvad|hvornår|hvem|hvor|hvordan|hvorfor|hvilke|hvilken|hvilket|hvor mange|hvor meget|hvor langt|hvor længe
        make=skriv|skrive|forklar|oversæt|opsummer|digt|historie|vittighed|opskrift|mail|e mail|email|brev|kode|idéer|ideer|tips|anbefal|hjælp|barn|børn|begyndere|bedre|voksen|elefant|tabe mig|tabe vægt
        recall=den|det|de|en|et|min|mit|mine
        count=en/et|to|tre|fire|fem|seks|syv|otte|ni|ti|elleve|tolv
        hours=et|to|tre|fire|fem|seks|syv|otte|ni|ti|elleve|tolv
        coming=næste|kommende
        how=hvordan
        done=påmindelse … oprettet|påmindelse … tilføjet|begivenhed … tilføjet
        fill=er|var|har|havde|i|på|en|et|den|det|de|der|til|for|af|og|om|noget|nogen|nogle|godt|timer|vis|sig|liste|listen|gøre|gjort|ud|ser|kommende|taget|nat|hvilende|mit|ellers|mere|andet|flere|fortæl|fortæl mig
        today=i dag|idag|dagens|i dags|her til morgen; tonight=i aften; tomorrow=i morgen|imorgen|morgendagens; after=i overmorgen|overmorgen; week=uge|denne uge|ugen|i denne uge|weekend|weekenden|i weekenden|denne uges|ugens; next=næste uge|i næste uge|næste uges
        past=i går|igår|i nat|sidste nat|i aftes|sidste uge
        sun=søndag|!søndage; mon=mandag; tue=tirsdag; wed=onsdag; thu=torsdag; fri=fredag; sat=lørdag
        at=kl|klokken|ved; h24=; am=om morgenen|om formiddagen|morgen|formiddag; pm=om eftermiddagen|eftermiddag; evening=om aftenen|aften; night=om natten
        unsure=halv|kvart|midnat|senere|næste måned
        every=hver; daily=hver dag|dagligt; workday=på hverdage|hver hverdag|hverdage
        in=om; min=minut|minutter|min; hr=time|timer; dy=dag|dage; wk=uge|uger; one=en|et; half=om en halv time; pre=på|til
        remind=mind mig om at {}|mind mig {} om at {}|mind mig {} om {}|mind mig på at {}|påmind mig om at {}|tilføj en påmindelse om {}|tilføj en påmindelse {}|opret en påmindelse {}|ny påmindelse {}|påmind mig {} om at {}|påmind mig {} om {}|@mind mig {}|@påmind mig {}|~mind mig om {}|~mind mig på {}|~påmind mig om {}
        event=tilføj {} til min kalender {}|tilføj {} til min kalender|tilføj {} i min kalender {}|tilføj {} i min kalender|tilføj {} til kalenderen {}|tilføj {} til kalenderen|sæt {} i min kalender {}|sæt {} i min kalender|ny begivenhed {}
        tick=marker {} som færdig|markér {} som færdig|marker {} som udført|markér {} som udført|marker {} som fuldført|kryds {} af
        cueRemind=mind mig|påmind mig|minde mig|tilføj en påmindelse|opret en påmindelse|ny påmindelse; cueEvent=tilføj|tilføje|sæt|ny begivenhed; cueTick=som færdig|som udført|som fuldført|som færdigt|som gjort
        glue=om|at|på; no=hvis|medmindre|men|ellers|i stedet; please=venligst|vær så venlig at|vil du
        claim=jeg har … tilføjet|jeg har … oprettet|jeg har … indstillet|jeg har … gemt|jeg har … sat|jeg har … markeret|!jeg minder dig|!jeg vil minde dig
        """,

        // MARK: Norwegian
        "nb": """
        cal=avtale|avtaler|møte|møter|hendelse|hendelser|kalender|kalenderen|planlagt|program|timeplan|opptatt|ledig|fri|travel|travelt|plan|planer|arrangement|arrangementer|tidsplan|timeplanen|avtalen
        rem=påminnelse|påminnelser|oppgave|oppgaver|forfaller|gjøremål|gjøremålsliste|to do|todo|handleliste|huskeliste|frist|frister|å gjøre|påminnelsene|oppgavene
        late=forfalt|forfalte|forsinket|forsinkede|over fristen|for sent|forfaltne|på overtid
        sleep=sovet|sov|søvn|sove|søvnen; move=skritt|skrittene|gått|gikk|gåtur|aktiv|aktivitet|beveget|stegtelling|stegtellingen|antall skritt|skrittelling
        heart=puls|hvilepuls|hjerterytme|pulsen|hvilepulsen|hjertefrekvens|hvilehjertefrekvens|hjertefrekvens*|hjerteslag; weight=vekt|vekten|veier|veid; gym=trening|treninger|trent|treningsøkt|treningsøkter|økt|økter|trente|øvelser|treningsøvelser|treningsøktene|trener
        myday=dagen min; myweek=uken min|uka mi
        on=hva har jeg|har jeg noe|hva skjer|skjer det noe|hva er det|er det noe|hva skal jeg|hva står|hva annet skjer|hva mer har jeg|hva har jeg ellers|hva annet
        mine=jeg|min|mitt|mine|mi|meg
        ask=hva|når|hvem|hvor|hvordan|hvorfor|hvilke|hvilken|hvilket|hvor mange|hvor mye|hvor langt|hvor lenge
        make=skriv|skrive|forklar|oversett|oppsummer|dikt|historie|vits|oppskrift|e post|epost|mail|brev|kode|ideer|idéer|tips|anbefal|hjelp|barn|nybegynnere|bedre|voksen|elefant|setningen|setningene|historien|teksten|tabellen|ligningen|diktet|koden|avsnittet|gå ned i vekt
        recall=den|det|de|en|et|ei|min|mitt|mine
        count=en/et/ett|to|tre|fire|fem|seks|sju/syv|åtte|ni|ti|elleve|tolv
        hours=ett|to|tre|fire|fem|seks|sju/syv|åtte|ni|ti|elleve|tolv
        coming=neste|kommende
        how=hvordan
        done=påminnelse … lagt til|påminnelse … satt|hendelse … lagt til
        fill=er|var|har|hadde|i|på|en|et|den|det|de|som|til|for|av|og|om|noe|noen|godt|bra|timer|vis|si|liste|listen|gjøre|gjort|ut|ser|kommende|tatt|natt|mitt|ellers|mer|annet|flere|fortell|fortell meg
        today=i dag|idag|dagens|i dag tidlig|i dag morges; tonight=i kveld|ikveld; tomorrow=i morgen|imorgen|morgendagens; after=i overmorgen|overimorgen; week=uke|uken|uka|denne uken|denne uka|helg|helgen|helga|i helgen|i helga|denne ukens|ukens; next=neste uke|i neste uke|neste ukes
        past=i går|igår|i natt|inatt|natt til i dag|sist natt|i går kveld|forrige uke
        sun=søndag|!søndager; mon=mandag; tue=tirsdag; wed=onsdag; thu=torsdag; fri=fredag; sat=lørdag
        at=kl|klokken|klokka|ved; h24=; am=om morgenen|om formiddagen|morgen|formiddag; pm=om ettermiddagen|ettermiddag; evening=om kvelden|kveld; night=om natten|om natta
        unsure=halv|kvart|midnatt|senere|neste måned
        every=hver; daily=hver dag|daglig; workday=på hverdager|hver hverdag|hverdager
        in=om; min=minutt|minutter|min; hr=time|timer; dy=dag|dager; wk=uke|uker; one=en|et; half=om en halvtime|om en halv time; pre=på|til
        remind=minn meg på å {}|minn meg på at {}|minn meg {} på å {}|minn meg {} på {}|minn meg om å {}|påminn meg om å {}|påminn meg på å {}|legg til en påminnelse om {}|legg til en påminnelse {}|lag en påminnelse {}|ny påminnelse {}|husk å {}|@minn meg {}|~minn meg på {}|~minn meg om {}|~påminn meg om {}
        event=legg til {} i kalenderen min {}|legg til {} i kalenderen min|legg til {} i kalenderen {}|legg til {} i kalenderen|legg {} i kalenderen min {}|legg {} til i kalenderen min {}|legg {} til i kalenderen min|sett {} i kalenderen min|legg til {} i min kalender {}|ny hendelse {}
        tick=merk {} som fullført|marker {} som fullført|merk {} som ferdig|marker {} som ferdig|marker {} som utført|merk {} som utført|kryss av {}|kryss {} av|?fullfør {}
        cueRemind=minn meg|påminn meg|minne meg|legg til en påminnelse|lag en påminnelse|ny påminnelse|husk å; cueEvent=legg til|legg|legge til|ny hendelse; cueTick=som ferdig|som fullført|som utført|som gjort|som ferdigt
        glue=på|å|at|om; no=hvis|med mindre|men|ellers|i stedet; please=vennligst|er du snill|vær så snill
        claim=jeg har … lagt til|jeg la til|jeg har … opprettet|jeg har … satt|jeg har … lagret|jeg har … fullført|!jeg minner deg|!jeg skal minne deg
        """,

        // MARK: Swedish
        "sv": """
        cal=möte|möten|händelse|händelser|kalender|kalendern|bokning|bokningar|bokat|inbokat|planerat|planerad|schema|program|upptagen|ledig|ledigt|besök|avtalad tid|agenda|inplanerat|tider|schemalagt|schemaläggning|evenemang|bokad
        rem=påminnelse|påminnelser|uppgift|uppgifter|förfaller|att göra|att göra lista|att göra listan|todo|inköpslista|inköpslistan|deadline|deadlines
        late=försenad|försenade|försenat|förfallen|förfallna|förfallet|för sent
        sleep=sovit|sov|sömn|sömnen|sova; move=steg|gått|gick|promenerat|promenerade|aktiv|aktivitet|rört|stegräkning|stegräknare|antal steg
        heart=puls|vilopuls|hjärtfrekvens|pulsen|vilopulsen|hjärtrytm|hjärtslag; weight=vikt|väger|vägt|vikten; gym=träning|träningar|träningspass|tränat|tränade|pass|motionerade
        myday=min dag; myweek=min vecka
        on=vad har jag|har jag något|har jag nåt|vad händer|händer det något|vad finns|är det något|vad ska jag|vad står|vad gäller|vad mer har jag|vad har jag mer
        mine=jag|min|mitt|mina|mig
        ask=vad|när|vem|vilka|var|hur|varför|vilken|vilket|hur många|hur mycket|hur långt|hur länge
        make=skriv|skriva|förklara|översätt|sammanfatta|dikt|historia|skämt|recept|mejl|mail|e post|brev|kod|idéer|tips|rekommendera|hjälp|barn|nybörjare|bättre|vuxen|elefant|gå ner i vikt
        recall=den|det|de|en|ett|min|mitt|mina
        count=en/ett|två|tre|fyra|fem|sex|sju|åtta|nio|tio|elva|tolv
        hours=ett|två|tre|fyra|fem|sex|sju|åtta|nio|tio|elva|tolv
        coming=nästa|kommande
        how=hur
        done=påminnelse … tillagd|påminnelse … skapad|händelse … tillagd
        fill=är|var|har|hade|i|på|en|ett|den|det|de|som|till|för|av|och|om|något|några|nåt|bra|timmar|visa|säg|lista|listan|göra|gjort|ut|ser|kommande|tagit|natt|mitt|att|sett|mer|annat|fler|övrigt|berätta|berätta för mig
        today=idag|i dag|dagens|i morse; tonight=ikväll|i kväll; tomorrow=imorgon|i morgon|morgondagens; after=i övermorgon|övermorgon; week=vecka|veckan|denna vecka|den här veckan|i veckan|helg|helgen|i helgen|veckans; next=nästa vecka|i nästa vecka|nästa veckas
        past=igår|i går|i natt|inatt|natten|igår natt|igår kväll|förra veckan|senaste natten|förra natten
        sun=söndag|!söndagar; mon=måndag|!måndagar; tue=tisdag|!tisdagar; wed=onsdag|!onsdagar; thu=torsdag|!torsdagar; fri=fredag|!fredagar; sat=lördag|!lördagar
        at=kl|klockan|vid; h24=; am=på morgonen|på förmiddagen|morgon|förmiddag; pm=på eftermiddagen|eftermiddag; evening=på kvällen|kväll; night=på natten
        unsure=halv|kvart|lunch tid|lunchtid|middagstid|midnatt|senare|nästa månad
        every=varje|var; daily=varje dag|dagligen; workday=på vardagar|varje vardag|vardagar
        in=om; min=minut|minuter|min; hr=timme|timmar; dy=dag|dagar; wk=vecka|veckor; one=en|ett; half=om en halvtimme|om en halv timme; pre=på|till
        remind=påminn mig om att {}|påminn mig {} om att {}|påminn mig {} om {}|påminn mig att {}|lägg till en påminnelse om {}|lägg till en påminnelse {}|skapa en påminnelse om {}|skapa en påminnelse {}|ny påminnelse {}|@påminn mig {}|~påminn mig om {}
        event=lägg till {} i min kalender {}|lägg till {} i min kalender|lägg till {} i kalendern {}|lägg till {} i kalendern|lägg {} i min kalender {}|lägg {} i min kalender|lägg {} i kalendern|boka {} i min kalender {}|boka {} i kalendern|ny händelse {}
        tick=bocka av {}|bocka {} av|markera {} som klar|markera {} som klart|markera {} som slutförd|markera {} som slutfört|markera {} som färdig|markera {} som färdigt|markera {} som gjord|markera {} som gjort
        cueRemind=påminn mig|påminna mig|lägg till en påminnelse|skapa en påminnelse|ny påminnelse; cueEvent=lägg till|lägg|lägga till|boka|ny händelse; cueTick=bocka|som klar|som slutförd|bocka av|som klart|som färdig|som gjord|som gjort
        glue=om|att; no=om inte|men|annars|istället|såvida; please=snälla|tack|vänligen
        claim=jag har … lagt till|jag la till|jag har … skapat|jag har … ställt in|jag har … sparat|jag har … bockat av|!jag påminner dig|!jag ska påminna dig|!jag kommer att påminna dig
        """,

        // MARK: Finnish
        "fi": """
        cal=tapaaminen|tapaamisia|tapaamiset|tapaamista|!tapaamiseni|kokous|kokouksia|kokoukset|kokousta|!kokoukseni|tapahtuma|tapahtumia|tapahtumat|tapahtumaa|kalenteri*|aikataulu*|suunnitteilla|suunniteltu|varattu|vapaa|vapaata|kiireinen|kiire|ohjelmassa|ohjelma|menoja|menot|menoa|sovittu|suunniteltu*|ajanvarau*|tapaami*|sovittu*|varattu*|tapahtum*|!tapaamani|!aikatauluni
        rem=muistutus|muistutuksia|muistutukset|!muistutukseni|!muistutuksiani|muistutuksen|tehtävä|tehtäviä|tehtävät|!tehtäväni|!tehtäviäni|tehtävälista*|erääntyy|erääntyvät|erääntyvä|erääntyviä|ostoslista*|tehtävälistallani|erääntymässä|eräpäivä
        late=myöhässä|erääntynyt|erääntyneet|erääntyneitä|erääntyneiden|myöhästynyt|myöhästyneet|myöhästyn*
        sleep=!nukuin|nukuttu|uni|!uneni|unta|nukkua|unen|!nukuinko|!nukahdin|!nukahdinko|nukkunut|!olen nukkunut; move=askel|askelta|askeleita|askeleet|!kävelin|kävelty|kävellyt|!olin aktiivinen|aktiivinen|aktiivisuus|liikkunut|!liikuin|askelmäär*|askele*|kävel*|!askelmääräni|!kävelinkö
        heart=syke|!sykkeeni|leposyke|!leposykkeeni|sykettä|pulssi|!pulssini|sykkeen|sydämen syke|!sydämenlyöntini|sydämen sykkeeni|sydämen|!sydämen sykeeni|!sydämeni|sydänkäyrä|syke*|pulssi*|leposyke*; weight=paino|!painoni|!painan|painoa|paino*|!painan; gym=treeni|treenit|treenejä|!treenini|!treenasin|!treenasin|harjoitus|harjoituksia|harjoitukset|!harjoitukseni|treene*|treenannut|harjoitel*|urheil*|liikuntaa|!treenejäni
        myday=päiväni; myweek=viikkoni
        on=mitä minulla on|mitä mulla on|onko minulla mitään|onko minulla|mitä on|onko mitään|mitä tapahtuu|mitä kuuluu
        mine=minulla|minun|minä|mulla|mun|olen|olin|minua|minut|minulle|minusta
        ask=mitä|mikä|mitkä|milloin|koska|kuka|missä|miten|miksi|kuinka|kuinka monta|kuinka paljon|kuinka pitkään|kuinka pitkälle|paljonko|montako|onko
        make=kirjoita|selitä|käännä|tiivistä|runo|runoa|tarina|tarinaa|vitsi|vitsin|resepti|sähköposti|sähköpostia|kirje|koodi|koodia|ideoita|vinkkejä|suosittele|auta|lapsi|lapsen|aloittelijoille|paremmin|aikuisen|norsu|laihtua|laihduttaa
        count=yhden|kahden|kolmen|neljän|viiden|kuuden|seitsemän|kahdeksan|yhdeksän|kymmenen|yhdentoista|kahdentoista
        hours=yksi|kaksi|kolme|neljä|viisi|kuusi|seitsemän|kahdeksan|yhdeksän|kymmenen|yksitoista|kaksitoista
        coming=ensi|seuraava|seuraavana
        how=miten|kuinka
        done=muistutus … lisätty|muistutus … asetettu|tapahtuma … lisätty
        fill=on|ovat|oli|ei|ja|tai|jotain|mitään|joitain|yhtään|hyvin|tuntia|näytä|lista|listalla|tehdä|tehtävä|ottanut|otin|viime|yöllä|yön|asioita|jokin|joka|kuin|miltä|näyttää|muuta|vielä|lisää|kerro|kerro minulle
        today=tänään|tämän päivän|tänä aamuna|täksi päiväksi; tonight=tänä iltana|illalla|tänä yönä; tomorrow=huomenna|huomisen|huomiselle|huominen|huomiseksi; after=ylihuomenna; week=viikko|viikon|tällä viikolla|tämän viikon|viikonloppu|viikonloppuna|tänä viikonloppuna; next=ensi viikolla|ensi viikon|ensi viikko|seuraavalla viikolla
        past=eilen|viime yönä|viime yö|viime viikolla|eilisen
        sun=sunnuntaina|sunnuntai|!sunnuntaisin; mon=maanantaina|maanantai|!maanantaisin; tue=tiistaina|tiistai|!tiistaisin; wed=keskiviikkona|keskiviikko|!keskiviikkoisin; thu=torstaina|torstai|!torstaisin; fri=perjantaina|perjantai|!perjantaisin; sat=lauantaina|lauantai|!lauantaisin
        at=klo|kello; h24=; am=aamulla|aamupäivällä|aamuisin; pm=iltapäivällä|ip; evening=illalla|iltaisin; night=yöllä
        unsure=puoli|varttia|keskipäivällä|keskiyöllä|myöhemmin|ensi kuussa|kohta
        every=joka; daily=joka päivä|päivittäin; workday=arkisin|joka arkipäivä|arkipäivisin
        in=; later=kuluttua|päästä|sisällä; min=minuutin|minuuttia|min; hr=tunnin|tuntia; dy=päivän|päivää; wk=viikon|viikkoa; one=yhden; half=puolen tunnin kuluttua|puolen tunnin päästä; pre=
        remind=muistuta minua että {}|muistuta minua {}|muistuta mua {}|lisää muistutus {}|luo muistutus {}|uusi muistutus {}
        event=lisää kalenteriini {}|lisää kalenteriin {}|lisää {} kalenteriini {}|lisää {} kalenteriini|lisää {} kalenteriin {}|lisää {} kalenteriin|laita {} kalenteriini {}|laita {} kalenteriin|uusi tapahtuma {}
        tick=merkitse suoritetuksi {}|merkitse {} suoritetuksi|merkitse {} tehdyksi|merkitse tehdyksi {}|merkitse {} valmiiksi|merkitse valmiiksi {}
        cueRemind=lisää muistutus|luo muistutus|uusi muistutus|muistuta minua|muistuta mua|muistuttaa minua; cueEvent=lisää|laita|uusi tapahtuma; cueTick=suoritetuksi|tehdyksi|merkitse valmiiksi
        glue=että; no=jos|paitsi|mutta|muuten|sijaan; please=ole hyvä|kiitos|voisitko
        claim=lisäsin|olen lisännyt|loin|olen luonut|asetin|olen asettanut|tallensin|merkitsin|!muistutan sinua
        """,

        // MARK: Polish
        "pl": """
        cal=spotkanie|spotkania|spotkań|spotkaniu|wydarzenie|wydarzenia|wydarzeń|kalendarz|kalendarzu|kalendarza|wizyta|wizyty|wizytę|wizyt|terminy|terminów|zaplanowane|zaplanowano|zaplanowanego|plan|plany|planach|harmonogram|grafik|wolny|wolna|zajęty|zajęta|umówione|w planie|planie|umówiony|umówiona|zaplanowany
        rem=przypomnienie|przypomnienia|przypomnień|zadanie|zadania|zadań|do zrobienia|lista zadań|liście zadań|lista zakupów|terminie|mija termin|ma termin|mają termin|mijają|do zapłaty|termin
        late=zaległe|zaległy|zaległa|zaległych|zaległości|po terminie|spóźnione|przeterminowane|przeterminowanego|zaległego
        sleep=!spałem|!spałam|sen|snu|spać|!wyspałem się|!wyspałam się|!mi się spało|!spało|!wyspałem|!wyspałam|!spałem|!spałam; move=krok|kroki|kroków|!przeszedłem|!przeszłam|!chodziłem|aktywny|aktywna|aktywność|!zrobiłem kroków|szedłem|szłam|przeszedłem|przeszłam|przespacerowałem|!spacerowałem|!spacerowałam|!chodziłem|!chodziłam|liczba kroków
        heart=tętno|tętna|puls|pulsu|tętno spoczynkowe|spoczynkowe tętno|bicia serca|częstotliwość bicia serca|rytm serca; weight=!ważę|waga|wagę|moja waga|wagi; gym=trening|treningi|treningów|!ćwiczyłem|!ćwiczyłam|!trenowałem|!trenowałam|ćwiczenia|treningu|!ćwiczyłem|!ćwiczyłam|!trenowałem|!trenowałam
        myday=mój dzień; myweek=mój tydzień
        on=co mam|mam coś|czy mam coś|czy mam jakieś|co jest|co się dzieje|co mnie czeka|mam|co jutro|co dzisiaj|co dziś|co jeszcze mam|co jeszcze
        mine=ja|mój|moja|moje|moich|mojego|mojej|mojemu|mojm|moim|mnie|mi|mam|jestem|byłem|byłam|zrobiłem|zrobiłam|miałem|miałam
        ask=co|kiedy|kto|gdzie|jak|dlaczego|który|która|które|jakie|jaki|jaka|ile|czy|jak długo|jak daleko|z kim
        make=napisz|wyjaśnij|przetłumacz|podsumuj|streść|wiersz|historię|opowiadanie|dowcip|żart|przepis|mail|maila|e mail|email|list|kod|pomysły|porady|poleć|pomóż|dziecko|dziecka|początkujących|lepiej|dorosłego|słoń|schudnąć
        count=jeden/jedną/jedna|dwa/dwie|trzy|cztery|pięć|sześć|siedem|osiem|dziewięć|dziesięć|jedenaście|dwanaście
        hours=pierwszej|drugiej|trzeciej|czwartej|piątej|szóstej|siódmej|ósmej|dziewiątej|dziesiątej|jedenastej|dwunastej
        coming=następny|następną|następnym|przyszły|przyszłą|przyszłym|najbliższy|najbliższą
        how=jak
        done=przypomnienie … dodane|przypomnienie … ustawione|wydarzenie … dodane|dodano|ustawiono
        fill=jest|są|był|była|było|mam|w|we|na|z|do|i|a|coś|jakieś|jakiś|się|dobrze|godzin|godziny|pokaż|powiedz|lista|listę|zrobić|zrobiłem|zrobiłam|minionej|nocy|dla|mojm|o|za|cokolwiek|wygląda|czegoś|to|jeszcze|innego|więcej|porównaniu|normą|opowiedz
        today=dziś|dzisiaj|dzisiejsze|dzisiejszy|dziś rano|dzisiejszych; tonight=dziś wieczorem|dzisiaj wieczorem; tomorrow=jutro|jutrzejsze|jutrzejszy|na jutro; after=pojutrze; week=tydzień|tygodniu|w tym tygodniu|ten tydzień|tygodnia|weekend|w ten weekend; next=przyszłym tygodniu|w przyszłym tygodniu|przyszły tydzień|następnym tygodniu|w następnym tygodniu
        past=wczoraj|ostatniej nocy|zeszłej nocy|minionej nocy|dziś w nocy|w zeszłym tygodniu|tej nocy
        sun=niedziela|niedzielę|niedziele; mon=poniedziałek|!poniedziałki; tue=wtorek|!wtorki; wed=środa|środę|środy; thu=czwartek|!czwartki; fri=piątek|!piątki; sat=sobota|sobotę|soboty
        at=o godzinie|o godz|o|około; h24=; am=rano|przed południem; pm=po południu; evening=wieczorem; night=w nocy
        unsure=południe|północy|wpół|pół|kwadrans|później|w przyszłym miesiącu
        every=co|w każdy|w każdą|każdy|każdą; daily=codziennie|każdego dnia|co dzień; workday=w dni robocze|w każdy dzień roboczy
        in=za; min=minutę|minuty|minut|min; hr=godzinę|godziny|godzin; dy=dzień|dni; wk=tydzień|tygodnie|tygodni; one=jedną|jeden; half=za pół godziny; pre=w|we|na
        remind=przypomnij mi że mam {}|przypomnij mi żebym {}|przypomnij mi aby {}|przypomnij mi żeby {}|przypomnij mi {}|przypomnij mi {} żebym {}|przypomnij mi {} o {}|dodaj przypomnienie o {}|dodaj przypomnienie {}|utwórz przypomnienie {}|nowe przypomnienie {}|~przypomnij mi o {}
        event=dodaj {} do mojego kalendarza {}|dodaj {} do mojego kalendarza|dodaj {} do kalendarza {}|dodaj {} do kalendarza|dodaj do mojego kalendarza {}|dodaj do kalendarza {}|wpisz {} do kalendarza {}|wpisz {} do kalendarza|nowe wydarzenie {}
        tick=oznacz jako ukończone {}|oznacz {} jako ukończone|oznacz jako wykonane {}|oznacz {} jako wykonane|oznacz {} jako zrobione|oznacz jako zrobione {}|odhacz {}
        cueRemind=dodaj przypomnienie|utwórz przypomnienie|nowe przypomnienie|przypomnij mi|przypomnieć mi|mi przypomnieć|mi … przypomnieć; cueEvent=dodaj|dodać|wpisz|nowe wydarzenie; cueTick=odhacz|jako ukończone|jako wykonane|jako zrobione
        glue=o|że|żebym|aby|żeby|mam; no=jeśli|jeżeli|chyba|ale|inaczej|zamiast; please=proszę|czy możesz|czy mógłbyś|czy mogłabyś
        claim=dodałem|dodałam|utworzyłem|utworzyłam|ustawiłem|ustawiłam|zapisałem|zapisałam|oznaczyłem|oznaczyłam|!przypomnę ci
        """,

        // MARK: Czech
        "cs": """
        cal=schůzka|schůzku|schůzky|schůzek|schůze|událost|události|událostí|kalendář|kalendáři|kalendáře|naplánováno|naplánovaného|naplánované|plán|plány|plánu|rozvrh|program|volno|volný|volná|obsazeno|zaneprázdněný|jednání|programu|na programu
        rem=připomínka|připomínku|připomínky|připomínek|úkol|úkoly|úkolů|k vyřízení|splnit|termín splnění|nákupní seznam|nákupním seznamu|má termín|termín
        late=po termínu|zpožděné|zpožděno|prošlé|prošlý|opožděné|po splatnosti|propadlé
        sleep=!spal jsem|!spala jsem|!spal|!spala|spánek|spánku|spát|!jsem spal|!jsem spala|!spalo|!se mi spalo|vyspal|vyspala|spal|spala; move=krok|kroky|kroků|!ušel jsem|!ušla jsem|!jsem ušel|!jsem ušla|aktivní|aktivita|aktivitu|počet kroků|ušel|ušla|chodil|chodila
        heart=tep|tepovou frekvenci|tepová frekvence|klidový tep|klidová tepová frekvence|srdeční tep|srdeční frekvence|puls; weight=!vážím|váha|váhu|hmotnost|!vážím; gym=trénink|tréninky|tréninků|cvičení|!cvičil jsem|!cvičila jsem|!jsem cvičil|!jsem cvičila|cvičil|cvičila|trénoval|trénovala
        myday=můj den; myweek=můj týden
        on=co mám|mám něco|co se děje|děje se něco|co je|co mě čeká|mám|je něco|co dalšího je|co dalšího mám
        mine=já|můj|moje|má|mého|mém|mému|mé|mně|mi|mě|mám|jsem|svůj|svém
        ask=co|kdy|kdo|kde|jak|proč|který|která|které|jaké|jaký|jaká|kolik|jak dlouho|jak daleko|na co
        make=napiš|napište|vysvětli|přelož|vyprávěj|shrň|báseň|příběh|povídku|vtip|recept|mail|e mail|email|dopis|kód|nápady|tipy|doporuč|pomoz|dítě|začátečníky|lépe|dospělého|slon|větu|text|tabulku|rovnici|odstavec|věty|zhubnout
        count=jeden/jednu/jedna|dva/dvě|tři|čtyři|pět|šest|sedm|osm|devět|deset|jedenáct|dvanáct
        hours=jednu|dvě|tři|čtyři|pět|šest|sedm|osm|devět|deset|jedenáct|dvanáct
        coming=příští|příštího|nadcházející
        how=jak
        done=připomínka … přidána|připomínka … nastavena|událost … přidána
        fill=je|jsou|byl|byla|bylo|jsem|mám|v|ve|na|s|se|k|a|i|do|něco|nějaké|nějaký|nějakou|dobře|hodin|hodiny|ukaž|seznam|udělat|udělal|udělala|pro|si|to|vypadá|noci|minulé|z|o|dalšího|další|ještě|jiného|porovnání|obvyklým|obvykle|řekni|řekněte
        today=dnes|dneska|dnešní|dnes ráno; tonight=dnes večer; tomorrow=zítra|zítřejší|na zítra; after=pozítří; week=týden|tento týden|tohoto týdne|tomto týdnu|víkend|o víkendu|tento víkend; next=příští týden|příštím týdnu|v příštím týdnu
        past=včera|minulou noc|dnes v noci|včera v noci|poslední noc|minulé noci|minulý týden
        sun=neděle|neděli; mon=pondělí; tue=úterý; wed=středa|středu|středy; thu=čtvrtek; fri=pátek; sat=sobota|sobotu|soboty
        at=v|ve|kolem|od; h24=hodin|hodiny|hod|h; am=ráno|dopoledne; pm=odpoledne; evening=večer; night=v noci
        unsure=poledne|půlnoc|půl|čtvrt|tři čtvrtě|později|příští měsíc
        every=každý|každou|každé; daily=každý den|denně; workday=ve všední dny|každý všední den|každý pracovní den
        in=za; min=minutu|minuty|minut|min; hr=hodinu|hodiny|hodin; dy=den|dny|dní; wk=týden|týdny|týdnů; one=jednu|jeden; half=za půl hodiny; pre=v|ve|na
        remind=připomeň mi abych {}|připomeň mi že {}|připomeň mi {} abych {}|připomeň mi {}|připomeňte mi abych {}|připomeňte mi {}|přidej připomínku {}|vytvoř připomínku {}|nová připomínka {}
        event=přidej {} do mého kalendáře {}|přidej {} do mého kalendáře|přidej {} do kalendáře {}|přidej {} do kalendáře|přidej do kalendáře {}|dej {} do kalendáře {}|dej {} do kalendáře|nová událost {}
        tick=označ {} jako splněné|označ {} jako dokončené|označ {} jako hotové|označ jako splněné {}|označ jako dokončené {}|odškrtni {}|?dokonči {}
        cueRemind=přidej připomínku|vytvoř připomínku|nová připomínka|připomeň mi|připomeňte mi|připomenout mi|mi připomenout|mi … připomenout; cueEvent=přidej|přidat|nová událost; cueTick=odškrtni|jako splněné|jako hotové|jako dokončené
        glue=abych|že|aby; no=pokud|když|jestli|ledaže|ale|jinak|místo; please=prosím
        claim=přidal jsem|přidala jsem|vytvořil jsem|nastavil jsem|uložil jsem|označil jsem|!připomenu ti|!připomenu vám
        """,

        // MARK: Slovak
        "sk": """
        cal=stretnutie|stretnutia|stretnutí|udalosť|udalosti|udalostí|kalendár|kalendári|kalendára|schôdzka|schôdzku|schôdzky|naplánované|naplánovaného|plán|plány|pláne|rozvrh|program|programe|voľno|voľný|voľná|zaneprázdnený
        rem=pripomienka|pripomienku|pripomienky|pripomienok|úloha|úlohu|úlohy|úloh|na vybavenie|splniť|nákupný zoznam|zoznam úloh|má termín|termín|s termínom
        late=po termíne|oneskorené|omeškané|zmeškané|po splatnosti
        sleep=!spal som|!spala som|!som spal|!som spala|spánok|spánku|spať|!spalo|!sa mi spalo|vyspal|vyspala|spal|spala; move=krok|kroky|krokov|!prešiel som|!som prešiel|!som prešla|aktívny|aktívna|aktivita|počet krokov|prešiel|prešla|chodil|chodila
        heart=tep|pokojový tep|srdcová frekvencia|srdcový tep|pulz|tepová frekvencia; weight=!vážim|váha|váhu|hmotnosť|!vážim; gym=tréning|tréningy|tréningov|cvičenie|!cvičil som|!som cvičil|!som cvičila|cvičil|cvičila|trénoval|trénovala
        myday=môj deň; myweek=môj týždeň
        on=čo mám|mám niečo|čo sa deje|deje sa niečo|čo je|čo ma čaká|mám|je niečo
        mine=ja|môj|moja|moje|môjho|mojom|mojej|ma|mi|mne|mám|som|svoj|svojom
        ask=čo|kedy|kto|kde|ako|prečo|ktorý|ktorá|ktoré|aké|aký|aká|koľko|ako dlho|ako ďaleko|na čo
        make=napíš|napíšte|vysvetli|prelož|rozprávaj|zhrň|báseň|príbeh|poviedku|vtip|recept|mail|e mail|email|list|kód|nápady|tipy|odporuč|pomôž|dieťa|začiatočníkov|lepšie|dospelého|slon|schudnúť
        count=jeden/jednu/jedna|dva/dve|tri|štyri|päť|šesť|sedem|osem|deväť|desať|jedenásť|dvanásť
        hours=jednej|druhej|tretej|štvrtej|piatej|šiestej|siedmej|ôsmej|deviatej|desiatej|jedenástej|dvanástej
        coming=budúci|budúcu|najbližší|najbližšiu
        how=ako
        done=pripomienka … pridaná|pripomienka … nastavená|udalosť … pridaná
        fill=je|sú|bol|bola|bolo|som|mám|v|vo|na|s|so|sa|k|a|i|do|niečo|nejaké|nejaký|nejakú|dobre|hodín|hodiny|ukáž|zoznam|urobiť|urobil|urobila|pre|si|to|vyzerá|noci|minulej|z|o|ďalšie|ešte|iné|porovnaní|obvyklým|povedz|povedzte
        today=dnes|dnešné|dnešný|dnes ráno; tonight=dnes večer; tomorrow=zajtra|zajtrajšie|na zajtra; after=pozajtra; week=týždeň|tento týždeň|tohto týždňa|tomto týždni|víkend|cez víkend|tento víkend; next=budúci týždeň|budúcom týždni|ďalší týždeň|nasledujúci týždeň
        past=včera|minulú noc|dnes v noci|včera v noci|poslednú noc|minulej noci|minulý týždeň
        sun=nedeľa|nedeľu; mon=pondelok; tue=utorok; wed=streda|stredu; thu=štvrtok; fri=piatok; sat=sobota|sobotu
        at=o|okolo|od; h24=hodine|hodín|hod|h; am=ráno|doobeda|predpoludním; pm=popoludní|poobede; evening=večer; night=v noci
        unsure=poludnie|polnoc|pol|štvrť|trištvrte|neskôr|budúci mesiac
        every=každý|každú|každé; daily=každý deň|denne; workday=cez pracovné dni|každý pracovný deň|v pracovné dni
        in=o; min=minútu|minúty|minút|min; hr=hodinu|hodiny|hodín; dy=deň|dni|dní; wk=týždeň|týždne|týždňov; one=jednu|jeden; half=o pol hodiny; pre=v|vo|na
        remind=pripomeň mi aby som {}|pripomeň mi že {}|pripomeň mi {} aby som {}|pripomeň mi {}|pripomeňte mi aby som {}|pripomeňte mi {}|pridaj pripomienku {}|vytvor pripomienku {}|nová pripomienka {}
        event=pridaj {} do môjho kalendára {}|pridaj {} do môjho kalendára|pridaj {} do kalendára {}|pridaj {} do kalendára|pridaj do kalendára {}|daj {} do kalendára {}|daj {} do kalendára|nová udalosť {}
        tick=označ ako dokončené {}|označ {} ako dokončené|označ ako splnené {}|označ {} ako splnené|označ {} ako hotové|odškrtni {}
        cueRemind=pridaj pripomienku|vytvor pripomienku|nová pripomienka|pripomeň mi|pripomeňte mi|pripomenúť mi|mi pripomenúť|mi … pripomenúť; cueEvent=pridaj|pridať|nová udalosť; cueTick=odškrtni|ako dokončené|ako hotové|ako splnené
        glue=že|aby|som; no=ak|keď|ale|inak|namiesto|pokiaľ; please=prosím
        claim=pridal som|pridala som|vytvoril som|nastavil som|uložil som|označil som|!pripomeniem ti|!pripomeniem vám
        """,

        // MARK: Croatian
        "hr": """
        cal=sastanak|sastanci|sastanke|sastanaka|sastanka|događaj|događaji|događaje|događaja|kalendar|kalendaru|kalendara|termin|termini|termine|termina|zakazano|planirano|planirane|plan|planovi|raspored|rasporedu|obaveza|obaveze|obaveza|slobodan|slobodna|zauzet|zauzeta
        rem=podsjetnik|podsjetnici|podsjetnike|podsjetnika|zadatak|zadaci|zadatke|zadataka|rok|rokovi|dospijeva|dospijevaju|za obaviti|popis zadataka|popis za kupnju|dospijeće|treba obaviti|obaviti|treba napraviti
        late=zakašnjelo|zakašnjeli|zakašnjele|zakašnjelih|kasni|kasne|prekoračen|prekoračeni|istekao|istekli|prošao rok
        sleep=!spavao sam|!spavala sam|!sam spavao|!sam spavala|san|sna|spavanje|spavati|naspavao|naspavala|spavao|spavala; move=korak|koraci|korake|koraka|!prohodao sam|!sam prohodao|!sam prešao|!hodao sam|aktivan|aktivna|aktivnost|broj koraka|hodao|hodala|prošetao|prošetala
        heart=puls|otkucaji srca|otkucaja srca|broj otkucaja|otkucaji|srčani ritam|puls u mirovanju; weight=!težim|težina|težinu|kilaža|težak|teška; gym=trening|treninzi|treninge|treninga|!vježbao sam|!sam vježbao|!sam vježbala|vježbe|vježbao|vježbala|trenirao|trenirala
        myday=moj dan; myweek=moj tjedan
        on=što imam|imam li nešto|imam li|imam li što|što ima|ima li nešto|ima li što|što se događa|što je|što me čeka|imam
        mine=ja|moj|moja|moje|mojem|mom|mojim|mojih|mi|me|mene|imam|sam|svoj
        ask=što|kada|kad|tko|gdje|kako|zašto|koji|koja|koje|kakav|kakvi|kakve|koliko|koliko dugo|koliko daleko|čega
        make=napiši|objasni|prevedi|ispričaj|sažmi|pjesmu|pjesma|priču|priča|vic|recept|mail|e mail|email|pismo|kod|ideje|savjeti|preporuči|pomozi|dijete|djetetu|početnike|bolje|odrasle|slon|rečenicu|rečenice|tekst|tablicu|jednadžbu|odlomak|smršavjeti
        count=jedan/jednu/jedna|dva/dvije|tri|četiri|pet|šest|sedam|osam|devet|deset|jedanaest|dvanaest
        hours=jedan|dva|tri|četiri|pet|šest|sedam|osam|devet|deset|jedanaest|dvanaest
        coming=sljedeći|sljedeću|sljedeće|idući|iduću
        how=kako
        done=podsjetnik … dodan|podsjetnik … postavljen|događaj … dodan
        fill=je|su|bio|bila|bilo|li|sam|imam|u|na|s|i|a|za|od|do|nešto|neki|neke|neku|ikakve|ikakvih|dobro|sati|pokaži|popis|napraviti|napravio|napravila|se|to|izgleda|noć|prošle|prošlu|noći|koju|obaviti|danas ne|još|drugo|treba|reci|recite
        today=danas|današnji|današnje|jutros; tonight=večeras|noćas; tomorrow=sutra|sutrašnji|sutrašnje|za sutra; after=prekosutra; week=tjedan|ovaj tjedan|ovog tjedna|ovoga tjedna|tjedna|vikend|ovaj vikend|za vikend; next=sljedeći tjedan|sljedećeg tjedna|idući tjedan|idućeg tjedna
        past=jučer|sinoć|prošle noći|prošlu noć|noćas|prošli tjedan
        sun=nedjelja|nedjelju|nedjelje; mon=ponedjeljak|ponedjeljka; tue=utorak|utorka; wed=srijeda|srijedu|srijede; thu=četvrtak|četvrtka; fri=petak|petka; sat=subota|subotu|subote
        at=u|oko; h24=sati|sata|sat|h; am=ujutro|prijepodne; pm=popodne|poslijepodne; evening=navečer; night=noću
        unsure=podne|ponoć|pola|četvrt|kasnije|sljedeći mjesec
        every=svaki|svake|svakog|svaku; daily=svaki dan|svakodnevno|svakog dana; workday=radnim danom|svaki radni dan|radnim danima
        in=za; min=minutu|minute|minuta|min; hr=sat|sata|sati; dy=dan|dana; wk=tjedan|tjedna|tjedana; one=jedan|jednu; half=za pola sata; pre=u|na
        remind=podsjeti me da {}|podsjeti me {} da {}|podsjeti me {} na {}|podsjeti me {}|podsjetite me da {}|podsjetite me {}|dodaj podsjetnik {}|napravi podsjetnik {}|novi podsjetnik {}|~podsjeti me na {}
        event=dodaj {} u moj kalendar {}|dodaj {} u moj kalendar|dodaj {} u kalendar {}|dodaj {} u kalendar|dodaj u kalendar {}|stavi {} u kalendar {}|stavi {} u kalendar|novi događaj {}
        tick=označi {} kao dovršeno|označi {} kao dovršen|označi {} kao gotovo|označi {} kao obavljeno|označi kao dovršeno {}|označi kao gotovo {}|?dovrši {}
        cueRemind=dodaj podsjetnik|napravi podsjetnik|novi podsjetnik|podsjeti me|podsjetite me|podsjetiti me|me podsjetiti|me … podsjetiti; cueEvent=dodaj|dodati|stavi|novi događaj; cueTick=kao dovršeno|kao gotovo|kao obavljeno
        glue=da|na; no=ako|osim|ali|inače|umjesto; please=molim te|molim vas|molim
        claim=dodao sam|dodala sam|napravio sam|postavio sam|spremio sam|označio sam|!podsjetit ću
        """,

        // MARK: Hungarian
        "hu": """
        cal=találkozó|!találkozóm|találkozóim|találkozók|megbeszélés|megbeszélések|megbeszélésem|megbeszéléseim|esemény|események|eseményem|eseményeim|naptár|naptáram|naptáramban|naptárban|naptáramba|időpont|!időpontom|időpontjaim|program|programom|programjaim|napirend|beosztásom|szabad|szabad vagyok|elfoglalt|tervezve|tervezett|teendő|programban|betervezve|beütemezve|időpontok|!ráérek
        rem=emlékeztető|emlékeztetőm|emlékeztetők|!emlékeztetőim|emlékeztetőt|emlékeztetőket|feladat|feladatok|feladatom|!feladataim|feladatokat|esedékes|teendőlista|teendőlistámon|!teendőim|bevásárlólista|határidő|határideje|teendőlistám|teendő|teendők
        late=lejárt|késésben|elmaradt|lejártak|késik|elkésett|késnek|lejártan
        sleep=!aludtam|alvás|!alvásom|aludni|alvást|!aludtam|!kialudtam; move=lépés|lépést|lépések|!lépésem|!gyalogoltam|!sétáltam|aktív|!aktív voltam|aktivitás|!mentem|!lépéseim|lépésszám|lépésszámom|!gyalogoltam|!sétáltam
        heart=pulzus|!pulzusom|nyugalmi pulzus|!nyugalmi pulzusom|szívverés|!szívritmusom|!pulzusom; weight=!súlyom|súly|!testsúlyom|!nyomok|testsúly|kilós vagyok|nyomok; gym=edzés|edzések|!edzésem|!edzéseim|!edzettem|edzést|edzéseket|!edzettem|!sportoltam|!edzéseim
        myday=a napom|napom; myweek=a hetem|hetem
        on=mi van|mim van|mim lesz|van valami|van valamim|van|mi lesz|mi vár rám|mi történik|van e valami|lesz valamim
        mine=én|nekem|voltam|vagyok|tettem|megtettem|mim
        ask=mi|mit|mik|mikor|ki|hol|hogyan|hogy|miért|melyik|milyen|hány|mennyi|mennyit|meddig|mennyire|milyen messzire
        make=írj|írd|magyarázd|fordítsd|fordíts|mesélj|mondj|foglald|verset|vers|történetet|viccet|vicc|recept|receptet|e mailt|emailt|levelet|kódot|ötletek|tippek|ajánlj|segíts|gyerek|gyereknek|kezdőknek|jobban|felnőtt|elefánt|lefogyni|fogyni
        recall=a|az|egy
        count=egy|két/kettő|három|négy|öt|hat|hét|nyolc|kilenc|tíz|tizenegy|tizenkettő/tizenkét
        coming=jövő|következő
        how=hogyan
        done=emlékeztető … hozzáadva|emlékeztető … beállítva|esemény … hozzáadva
        fill=a|az|egy|van|volt|vannak|és|e|valami|valamilyen|bármilyen|jól|órát|óra|mutasd|meg|listám|lista|csinálni|kell|néz|ki|tegnapi|éjjel|milyen|esik|szerepel|rajta|mai napra|más|még|egyéb|mondd|mondja
        today=ma|mai|a mai|ma reggel; tonight=ma este; tomorrow=holnap|holnapi|holnapra; after=holnapután; week=hét|héten|ezen a héten|a héten|heti|hétvége|hétvégén|a hétvégén; next=jövő hét|jövő héten|a jövő héten|következő héten|jövő heti|a jövő heti|következő heti
        past=tegnap|tegnap éjjel|múlt éjjel|az éjjel|ma éjjel|múlt héten|az éjszaka|tegnap este
        sun=vasárnap|vasárnapra; mon=hétfő|hétfőn|hétfőre; tue=kedd|kedden|keddre; wed=szerda|szerdán|szerdára; thu=csütörtök|csütörtökön|csütörtökre; fri=péntek|pénteken|péntekre; sat=szombat|szombaton|szombatra
        at=; h24=kor|óra|órakor; am=reggel|délelőtt|hajnali|hajnalban|de; pm=délután|du; evening=este; night=éjjel|éjszaka
        unsure=dél|délben|éjfél|éjfélkor|negyed|háromnegyed|később|jövő hónapban|egykor|kettőkor|háromkor|négykor|ötkor|hatkor|hétkor|nyolckor|kilenckor|tízkor|tizenegykor|tizenkettőkor
        every=minden; daily=minden nap|naponta; workday=minden hétköznap|hétköznapokon|munkanapokon
        in=; later=múlva; min=perc|percen; hr=óra; dy=nap; wk=hét; one=egy; half=fél óra múlva; pre=
        remind=emlékeztess hogy {}|emlékeztess {} hogy {}|emlékeztess arra hogy {}|emlékeztessen hogy {}|adj hozzá egy emlékeztetőt {}|új emlékeztető {}|@emlékeztess {}|@emlékeztessen {}
        event=vedd fel a naptáramba {}|vedd fel a naptárba {}|vedd fel {} a naptáramba|vedd fel {} a naptárba|add hozzá a naptáramhoz {}|add hozzá a naptárhoz {}|add hozzá {} a naptáramhoz|add hozzá {} a naptárhoz|tedd be a naptáramba {}|új esemény {}
        tick=jelöld befejezettnek {}|jelöld befejezettként {}|jelöld késznek {}|jelöld {} befejezettnek|jelöld {} késznek|pipáld ki {}
        cueRemind=emlékeztess|emlékeztessen|emlékeztetni|emlékeztetnél|új emlékeztető|adj hozzá egy emlékeztetőt; cueEvent=vedd fel|add hozzá|tedd be|új esemény; cueTick=pipáld|befejezettnek|késznek|befejezettként|jelöld késznek|pipáld ki
        glue=hogy|arra; no=ha|kivéve|hacsak|de|különben|helyett; please=kérlek|kérem|légy szíves
        claim=hozzáadtam|felvettem|létrehoztam|beállítottam|elmentettem|megjelöltem|!emlékeztetni foglak|!emlékeztetlek
        """,

        // MARK: Romanian
        "ro": """
        cal=întâlnire|întâlniri|întâlnirile|întâlnirea|ședință|ședințe|ședințele|eveniment|evenimente|evenimentele|calendar|calendarul|calendarului|programare|programări|programările|programat|programul|program|agendă|agenda|planificat|liber|liberă|ocupat|ocupată|programată
        rem=memento|mementouri|mementourile|mementoul|sarcină|sarcini|sarcinile|scadent|scadentă|scadente|de făcut|lista de cumpărături|listă de sarcini|lista de sarcini|termen|reamintiri
        late=restant|restante|restanță|restanțe|întârziat|întârziate|depășit|depășite|expirat
        sleep=!am dormit|dormit|somn|somnul|dormi|!am dormit; move=pas|pași|pașii|!am mers|mers|activ|activă|activitate|activitatea|!am parcurs|!m am mișcat|numărul de pași|!am mers|am umblat
        heart=puls|pulsul|ritm cardiac|ritmul cardiac|frecvența cardiacă|bătăi; weight=!cântăresc|greutate|greutatea|greutății|!cântăresc; gym=antrenament|antrenamente|antrenamentele|!m am antrenat|exerciții|exercițiile|am făcut sport|m am antrenat
        myday=ziua mea; myweek=săptămâna mea
        on=ce am|am ceva|ce este|este ceva|ce se întâmplă|ce mă așteaptă|ce urmează|am|ce altceva am|ce altceva mai am|ce mai am
        mine=eu|meu|mea|mei|mele|mă|m|mie|îmi|am|sunt|am fost|fost
        ask=ce|când|cine|unde|cum|de ce|care|cât|câtă|câți|câte|cât de|cât timp
        make=scrie|scrieți|explică|explicați|tradu|traduceți|povestește|rezumă|poezie|poem|poveste|glumă|rețetă|mail|e mail|email|scrisoare|cod|idei|sfaturi|recomandă|ajută|copil|copii|începători|mai bine|adult|elefant|propoziția|propozițiile|povestea|textul|tabelul|ecuația|poezia|codul|paragraful|slăbi|slăbesc
        recall=un|o
        count=un/o|doi/două|trei|patru|cinci|șase|șapte|opt|nouă|zece|unsprezece|doisprezece/douăsprezece
        hours=unu|două|trei|patru|cinci|șase|șapte|opt|nouă|zece|unsprezece|douăsprezece
        coming=viitoare|viitor|următoare|următor
        how=cum
        done=memento … adăugat|memento … setat|eveniment … adăugat
        fill=este|e|sunt|era|au|am|a|al|ai|ale|în|din|de|la|pe|pentru|și|sau|un|o|ceva|vreo|vreun|bine|ore|arată|lista|listă|fac|făcut|că|cu|să|noaptea|mea|meu|repaus|în repaus|cum|arăta|mi|altceva|mai|alte|mult|cât de mult|spune|spuneți
        today=azi|astăzi|de azi|de astăzi|azi dimineață; tonight=diseară|în seara asta|în această seară; tomorrow=mâine|de mâine; after=poimâine; week=săptămâna|săptămână|săptămâna aceasta|săptămâna asta|această săptămână|weekend|în weekend|weekendul acesta; next=săptămâna viitoare|săptămâna care vine|săptămâna următoare
        past=ieri|azi noapte|noaptea trecută|aseară|săptămâna trecută
        sun=duminică|duminica; mon=luni|lunea; tue=marți|marțea; wed=miercuri|miercurea; thu=joi|joia; fri=vineri|vinerea; sat=sâmbătă|sâmbăta
        at=la ora|la|ora|pe la; h24=h; am=dimineața|dimineață|am; pm=după amiaza|după amiază|pm; evening=seara|seară; night=noaptea
        unsure=la prânz|la amiază|miezul nopții|jumătate|sfert|mai târziu|luna viitoare
        every=în fiecare|fiecare; daily=în fiecare zi|zilnic; workday=în zilele lucrătoare|în fiecare zi lucrătoare|în timpul săptămânii
        in=peste|în; min=minut|minute|de minute|min; hr=oră|ore|de ore; dy=zi|zile|de zile; wk=săptămână|săptămâni; one=o|un; half=peste o jumătate de oră|peste jumătate de oră; pre=pe|de|pentru
        remind=amintește mi să {}|amintește mi că {}|amintește mi {} să {}|adu mi aminte să {}|reamintește mi să {}|adaugă un memento {}|creează un memento {}|memento nou {}|@amintește mi {}|@adu mi aminte {}|@reamintește mi {}|~amintește mi de {}|~adu mi aminte de {}
        event=adaugă {} în calendarul meu {}|adaugă {} în calendarul meu|adaugă {} în calendar {}|adaugă {} în calendar|adaugă în calendar {}|pune {} în calendar {}|pune {} în calendar|eveniment nou {}
        tick=marchează {} ca finalizat|marchează {} ca finalizată|marchează {} ca terminat|marchează {} ca făcut|marchează ca finalizat {}|bifează {}|?finalizează {}
        cueRemind=amintește mi|adu mi aminte|reamintește mi|să mi amintești|adaugă un memento|creează un memento|memento nou; cueEvent=adaugă|adăuga|pune|eveniment nou; cueTick=bifează|ca finalizat|ca făcut|ca finalizată|ca terminat
        glue=să|că|de; no=dacă|decât dacă|dar|altfel|în loc; please=te rog|vă rog
        claim=am adăugat|am creat|am setat|am programat|am salvat|am marcat|!îți voi aminti|!vă voi aminti|!o să ți amintesc
        """,

        // MARK: Greek
        "el": """
        cal=ραντεβού|συνάντηση|συναντήσεις|συνάντησή|σύσκεψη|συσκέψεις|γεγονός|γεγονότα|εκδήλωση|εκδηλώσεις|ημερολόγιο|ημερολόγιό|ημερολογίου|πρόγραμμα|πρόγραμμά|προγραμματισμένο|προγραμματισμένα|προγραμματιστεί|ελεύθερος|ελεύθερη|απασχολημένος|απασχολημένη|υποχρεώσεις
        rem=υπενθύμιση|υπενθυμίσεις|υπενθυμίσεών|υπενθυμίσεις μου|εργασία|εργασίες|λήγει|λήγουν|εκκρεμεί|εκκρεμότητες|για να κάνω|λίστα αγορών|λίστα εργασιών|προθεσμία|προθεσμίες
        late=εκπρόθεσμο|εκπρόθεσμη|εκπρόθεσμα|εκπρόθεσμες|καθυστερημένες|καθυστερημένα|έχει λήξει|καθυστερήσει|ληξιπρόθεσμα
        sleep=!κοιμήθηκα|ύπνος|ύπνο|ύπνου|κοιμηθώ|ύπνος μου|!κοιμήθηκα; move=βήμα|βήματα|!περπάτησα|περπάτημα|δραστήριος|δραστήρια|δραστηριότητα|!έκανα βήματα|ενεργός|αριθμός βημάτων|!περπάτησα
        heart=καρδιακός ρυθμός|καρδιακό ρυθμό|παλμοί|παλμούς|σφυγμός|σφυγμό|σφυγμοί|καρδιακοί παλμοί; weight=!ζυγίζω|βάρος|κιλά|!ζυγίζω; gym=προπόνηση|προπονήσεις|!γυμνάστηκα|άσκηση|ασκήσεις|!γυμνάστηκα|!προπονήθηκα
        myday=η μέρα μου|η ημέρα μου|μέρα μου|ημέρα μου; myweek=η εβδομάδα μου|εβδομάδα μου
        on=τι έχω|έχω κάτι|τι υπάρχει|υπάρχει κάτι|τι συμβαίνει|τι με περιμένει|έχω|τι παίζει|τι άλλο έχω
        mine=εγώ|μου|έχω|είμαι|ήμουν|έκανα|με
        ask=τι|πότε|ποιος|ποια|ποιο|ποιες|ποιοι|πού|πώς|γιατί|πόσο|πόση|πόσα|πόσες|πόσους
        make=γράψε|γράψτε|εξήγησε|εξηγήστε|μετάφρασε|συνόψισε|ποίημα|ιστορία|ανέκδοτο|συνταγή|email|mail|γράμμα|κώδικα|ιδέες|συμβουλές|πρότεινε|βοήθησε|παιδί|αρχάριους|καλύτερα|ενήλικα|ελέφαντας|πρόταση|προτάσεις|κείμενο|πίνακα|εξίσωση|παράγραφο|φράση|αδυνατίσω|χάσω βάρος
        recall=ο|η|το|τον|την|τη|τα|τις|τους|οι|ένα|μια
        count=μία/μια/ένα/έναν|δύο/δυο|τρία/τρεις|τέσσερα/τέσσερις|πέντε|έξι|επτά/εφτά|οκτώ/οχτώ|εννέα/εννιά|δέκα|έντεκα|δώδεκα
        hours=μία|δύο|τρεις|τέσσερις|πέντε|έξι|επτά/εφτά|οκτώ/οχτώ|εννέα/εννιά|δέκα|έντεκα|δώδεκα
        coming=επόμενη|επόμενο|ερχόμενη|ερχόμενο
        how=πώς
        done=υπενθύμιση … προστέθηκε|υπενθύμιση … ορίστηκε|γεγονός … προστέθηκε
        fill=είναι|ήταν|έχω|έχει|ο|η|το|οι|τα|τον|την|τη|του|της|των|τις|τους|σε|στο|στη|στην|στον|στις|για|από|και|να|ή|κάτι|κάποιο|κάποια|κάποιες|καλά|ώρες|δείξε|δείξε μου|λίστα|κάνω|έκανα|με|αυτή|αυτό|φαίνεται|πώς|νύχτα|ηρεμίας|σε ηρεμία|χθες το βράδυ|άλλο|άλλα|ακόμα|ακόμη|πες|πείτε
        today=σήμερα|σημερινό|σημερινά|σήμερα το πρωί; tonight=απόψε|σήμερα το βράδυ; tomorrow=αύριο|αυριανό|αυριανά; after=μεθαύριο; week=εβδομάδα|αυτή την εβδομάδα|αυτήν την εβδομάδα|σαββατοκύριακο|αυτό το σαββατοκύριακο; next=επόμενη εβδομάδα|την επόμενη εβδομάδα|ερχόμενη εβδομάδα|την άλλη εβδομάδα
        past=χθες|χτες|χθες το βράδυ|χθες βράδυ|χθες τη νύχτα|προηγούμενη νύχτα|την προηγούμενη εβδομάδα
        sun=κυριακή; mon=δευτέρα; tue=τρίτη; wed=τετάρτη; thu=πέμπτη; fri=παρασκευή; sat=σάββατο
        at=στις|στη|γύρω στις|κατά τις; h24=; am=π μ|πμ|το πρωί|πρωί|τα ξημερώματα; pm=μ μ|μμ|το απόγευμα|απόγευμα; evening=το βράδυ|βράδυ; midday=το μεσημέρι; night=τη νύχτα
        h12=η ώρα; unsure=μεσημέρι|μεσάνυχτα|μισή|και μισή|τέταρτο|αργότερα|επόμενο μήνα
        every=κάθε; daily=κάθε μέρα|κάθε ημέρα|καθημερινά; workday=τις καθημερινές|κάθε καθημερινή|τις εργάσιμες
        in=σε|μετά από; min=λεπτό|λεπτά|λεπτών; hr=ώρα|ώρες; dy=ημέρα|μέρα|ημέρες|μέρες; wk=εβδομάδα|εβδομάδες; one=μία|μια|ένα; half=σε μισή ώρα; pre=την|το|τη|για|στις
        remind=υπενθύμισέ μου να {}|υπενθύμισε μου να {}|υπενθύμισέ μου ότι {}|υπενθύμισέ μου {} να {}|υπενθύμισε μου {} να {}|θύμισέ μου να {}|θύμισε μου να {}|θύμισέ μου {} να {}|πρόσθεσε υπενθύμιση {}|νέα υπενθύμιση {}|@υπενθύμισέ μου {}|@υπενθύμισε μου {}|@θύμισέ μου {}|@θύμισε μου {}
        event=πρόσθεσε {} στο ημερολόγιό μου {}|πρόσθεσε {} στο ημερολόγιό μου|πρόσθεσε {} στο ημερολόγιο μου {}|πρόσθεσε {} στο ημερολόγιο μου|πρόσθεσε {} στο ημερολόγιο {}|πρόσθεσε {} στο ημερολόγιο|βάλε {} στο ημερολόγιό μου {}|βάλε {} στο ημερολόγιό μου|βάλε {} στο ημερολόγιο|νέο γεγονός {}
        tick=σημείωσε {} ως ολοκληρωμένο|σημείωσε {} ως ολοκληρωμένη|επισήμανε {} ως ολοκληρωμένο|σημείωσε ως ολοκληρωμένο {}|τσέκαρε {}|?ολοκλήρωσε {}
        cueRemind=υπενθύμισέ|υπενθύμισε|θύμισέ|θύμισε|να μου υπενθυμίσεις|πρόσθεσε υπενθύμιση|νέα υπενθύμιση; cueEvent=πρόσθεσε|προσθέσεις|βάλε|νέο γεγονός; cueTick=ως ολοκληρωμένο|τσέκαρε|ως ολοκληρωμένη
        glue=να|ότι; no=αν|εάν|εκτός|αλλά|αλλιώς|αντί; please=παρακαλώ|σε παρακαλώ
        claim=πρόσθεσα|δημιούργησα|όρισα|αποθήκευσα|ολοκλήρωσα|!θα σου υπενθυμίσω|!θα σας υπενθυμίσω
        """,

        // MARK: Russian
        "ru": """
        cal=встреча|встречи|встреч|встречу|встречам|событие|события|событий|календарь|календаре|календаря|расписание|расписании|расписания|запланировано|запланированные|запланированных|план|планы|планов|планах|совещание|совещания|совещаний|приём|свободен|свободна|занят|занята|мероприятия|мероприятий|дела|дел|график|записи|запись|запланированы|запланирован|приемы
        rem=напоминание|напоминания|напоминаний|задача|задачи|задач|список дел|списке дел|список задач|список покупок|нужно сделать|надо сделать|срок|сроки|истекает|истекают|выполнить|оплатить|сдать|задания|задание|должны быть выполнены|дела
        late=просрочено|просрочена|просрочен|просроченные|просроченных|просроченное|опоздал|пропущенные|просрочены
        sleep=!спал|!спала|!спалось|сон|сна|!поспал|!поспала|спать|!выспался|!выспалась|!спал|!спала; move=шаг|шаги|шагов|!прошёл|!прошла|!ходил|!ходила|активен|активна|активность|активным|активной|прошёл|прошла|ходил|ходила
        heart=пульс|пульса|чсс|частота сердечных сокращений|сердцебиение|пульс в покое; weight=!вешу|вес|масса|массу|!вешу; gym=тренировка|тренировки|тренировок|тренировку|!тренировался|!тренировалась|!занимался|занимался|занималась|тренировался|тренировалась|спортом
        myday=мой день; myweek=моя неделя
        on=что у меня|есть ли у меня|у меня есть|что на|что будет|что происходит|что меня ждёт|что намечено|есть что нибудь|какие дела|что ещё у меня|ещё у меня
        mine=я|мой|моя|моё|мои|моих|моего|моём|моей|мне|меня|мной|у меня
        ask=что|когда|кто|где|как|почему|зачем|какой|какая|какое|какие|каких|сколько|насколько|куда|чего|как долго|как далеко
        make=напиши|напишите|объясни|объясните|переведи|переведите|кратко|стихотворение|стих|историю|рассказ|анекдот|шутку|рецепт|письмо|мейл|код|идеи|советы|посоветуй|порекомендуй|помоги|ребёнок|ребёнку|начинающих|лучше|взрослого|слон|похудеть|сбросить вес
        count=один/одну|два/две|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать
        hours=час|два|три|четыре|пять|шесть|семь|восемь|девять|десять|одиннадцать|двенадцать
        coming=следующий|следующую|следующее|следующей|ближайший|ближайшую
        how=как
        done=напоминание … добавлено|напоминание … создано|напоминание … установлено|событие … добавлено
        fill=есть|ли|был|была|было|были|в|во|на|с|и|а|для|по|за|о|об|это|что нибудь|какие нибудь|какие либо|что то|хорошо|часов|часа|покажи|покажите|список|делать|сделать|сделал|сделала|прошлой|ночью|эту|этой|этом|выглядит|сейчас|покое|назначено|назначены|так|ли у|ещё|другие|другое|сравнении|обычным|расскажи|расскажите
        today=сегодня|сегодняшний|сегодняшние|на сегодня|сегодня утром; tonight=сегодня вечером; tomorrow=завтра|завтрашний|на завтра; after=послезавтра; week=неделя|неделе|неделю|на этой неделе|на неделе|эту неделю|выходные|на выходных|в эти выходные; next=следующей неделе|на следующей неделе|следующая неделя|следующую неделю
        past=вчера|прошлой ночью|сегодня ночью|этой ночью|вчера ночью|на прошлой неделе|вчера вечером
        sun=воскресенье|воскресенья|!воскресеньям; mon=понедельник|!понедельникам; tue=вторник|!вторникам; wed=среда|среду|!средам; thu=четверг|!четвергам; fri=пятница|пятницу|!пятницам; sat=суббота|субботу|!субботам
        at=в|около|к; h24=час|часа|часов|ч; am=утра|утром; pm=дня|днём; evening=вечера|вечером; night=ночи|ночью
        unsure=полдень|полночь|полдень|половина|половину|пол|полчаса|четверть|позже|попозже|в следующем месяце
        every=каждый|каждую|каждое|по; daily=каждый день|ежедневно; workday=по будням|каждый будний день|в будни
        in=через; min=минуту|минуты|минут|мин; hr=час|часа|часов; dy=день|дня|дней; wk=неделю|недели|недель; one=один|одну; half=через полчаса; pre=в|во|на
        remind=напомни мне что {}|напомни мне {} о {}|напомни мне {}|напомните мне {}|напомни {}|напомните {}|добавь напоминание {}|создай напоминание {}|новое напоминание {}|~напомни мне о {}|~напомни мне об {}|~напомни мне про {}|~напомни о {}
        event=добавь {} в мой календарь {}|добавь {} в мой календарь|добавь {} в календарь {}|добавь {} в календарь|добавь в мой календарь {}|добавь в календарь {}|добавьте {} в мой календарь {}|внеси {} в календарь {}|внеси {} в календарь|запиши {} в календарь|новое событие {}
        tick=отметь выполненным {}|отметь выполненной {}|отметь {} выполненным|отметь {} как выполненное|отметь {} как выполненную|отметьте {} как выполненное|отметь {} как сделанное|отметь как выполненное {}|отметь как выполненную {}
        cueRemind=напомни|напомните|добавь напоминание|создай напоминание|новое напоминание|напомнить мне|мне напомнить|мне … напомнить; cueEvent=добавь|добавьте|добавить|внеси|новое событие; cueTick=как выполненное|отметь выполненным|отметь выполненной|как выполненную|как сделанное
        glue=о|об|что|про|чтобы; no=если|кроме|но|иначе|вместо; please=пожалуйста
        claim=я добавил|добавил|я создал|создал|я установил|установил|я поставил|я сохранил|я отметил|!я напомню|!напомню вам|!напомню тебе
        """,

        // MARK: Ukrainian
        "uk": """
        cal=зустріч|зустрічі|зустрічей|подія|події|подій|подію|календар|календарі|календаря|розклад|розкладі|розкладу|заплановано|заплановані|запланованих|план|плани|планів|планах|нарада|наради|нарад|вільний|вільна|зайнятий|зайнята|справи|справ|графік|заплановане|запланована|записи
        rem=нагадування|завдання|завдань|список справ|списку справ|список завдань|список покупок|треба зробити|потрібно зробити|термін|терміни|спливає|виконати|зробити|сплатити|здати|справи|нагадувань
        late=прострочено|прострочене|прострочена|прострочений|прострочені|прострочених|простроченим
        sleep=!спав|!спала|!спалося|сон|сну|!поспав|!поспала|спати|!виспався|!виспалася|!спав|!спала; move=крок|кроки|кроків|!пройшов|!пройшла|!ходив|!ходила|активний|активна|активність|активним|пройшов|пройшла|ходив|ходила
        heart=пульс|пульсу|частота серцевих скорочень|серцебиття|пульс у спокої|чсс; weight=!важу|вага|вагу|!важу|маса; gym=тренування|тренувань|!тренувався|!тренувалася|!займався|тренувався|тренувалася|займався|займалася|спортом
        myday=мій день; myweek=мій тиждень
        on=що в мене|що у мене|чи є в мене|чи є у мене|у мене є|в мене є|що на|що буде|що відбувається|що на мене чекає|що заплановано|чи є щось|що ще в мене|що ще у мене
        mine=я|мій|моя|моє|мої|моїх|мого|моєму|моїй|мені|мене|у мене|в мене
        ask=що|коли|хто|де|як|чому|навіщо|який|яка|яке|які|яких|скільки|наскільки|куди|чого|чи|як довго|як далеко
        make=напиши|напишіть|поясни|поясніть|переклади|перекладіть|розповідь|стисло|вірш|історію|жарт|анекдот|рецепт|лист|листа|код|ідеї|поради|порадь|порекомендуй|допоможи|дитина|дитині|початківців|краще|дорослого|слон|схуднути
        count=один/одну/одна|два/дві|три|чотири|пʼять/п'ять|шість|сім|вісім|девʼять/дев'ять|десять|одинадцять|дванадцять
        hours=першій|другій|третій|четвертій|пʼятій/п'ятій|шостій|сьомій|восьмій|девʼятій/дев'ятій|десятій|одинадцятій|дванадцятій
        coming=наступний|наступну|наступного|наступної|найближчий|найближчу
        how=як
        done=нагадування … додано|нагадування … створено|нагадування … встановлено|подію … додано
        fill=є|чи|був|була|було|були|в|у|на|з|і|й|та|для|по|за|о|про|це|щось|якісь|які небудь|добре|годин|години|покажи|покажіть|список|робити|зробив|зробила|минулої|ночі|вночі|цього|цей|цьому|виглядає|спокої|призначено|ще|інше|інші|порівняно|зі|звичайним|який|розкажи|розкажіть
        today=сьогодні|сьогоднішні|на сьогодні|сьогодні вранці; tonight=сьогодні ввечері|сьогодні увечері; tomorrow=завтра|завтрашній|на завтра; after=післязавтра; week=тиждень|тижні|тижня|на цьому тижні|цього тижня|вихідні|на вихідних|цими вихідними; next=наступного тижня|на наступному тижні|наступний тиждень
        past=вчора|учора|минулої ночі|сьогодні вночі|цієї ночі|вчора ввечері|минулого тижня
        sun=неділя|неділю|!щонеділі; mon=понеділок|!щопонеділка; tue=вівторок|!щовівторка; wed=середа|середу|!щосереди; thu=четвер|!щочетверга; fri=п ятниця|п ятницю|!щоп ятниці; sat=субота|суботу|!щосуботи
        at=о|об|близько; h24=годині|година|годин|год; am=ранку|вранці|зранку; pm=дня|вдень; evening=вечора|ввечері|увечері; night=ночі|вночі
        unsure=полудень|опівдні|опівночі|пів|половина|чверть|пізніше|наступного місяця
        every=кожен|кожну|кожне|кожного|щотижня у; daily=щодня|кожен день|кожного дня; workday=у будні|щобудня|кожного буднього дня
        in=через|за; min=хвилину|хвилини|хвилин|хв; hr=годину|години|годин; dy=день|дні|днів; wk=тиждень|тижні|тижнів; one=одну|один; half=через пів години|за пів години|через півгодини; pre=у|в|на
        remind=нагадай мені що {}|нагадай мені {} про {}|нагадай мені {}|нагадайте мені {}|нагадай {}|нагадайте {}|додай нагадування {}|створи нагадування {}|нове нагадування {}|~нагадай мені про {}|~нагадай про {}
        event=додай {} до мого календаря {}|додай {} до мого календаря|додай {} до календаря {}|додай {} до календаря|додай {} в календар {}|додай {} в календар|додай {} у мій календар {}|додай до мого календаря {}|додай до календаря {}|додайте {} до мого календаря {}|нова подія {}
        tick=познач як виконане {}|познач як виконану {}|познач {} як виконане|познач {} як виконану|позначте {} як виконане|познач {} як зроблене|познач виконаним {}
        cueRemind=нагадай|нагадайте|додай нагадування|створи нагадування|нове нагадування|нагадати мені|мені нагадати|мені … нагадати; cueEvent=додай|додайте|додати|нова подія; cueTick=як виконане|познач виконаним|як виконану|як зроблене
        glue=що|про|щоб; no=якщо|крім|але|інакше|замість; please=будь ласка|чи можеш|чи можете|чи міг би ти
        claim=я додав|додав|додала|я створив|створив|я встановив|встановив|я зберіг|я позначив|!я нагадаю|!нагадаю вам|!нагадаю тобі
        """,

        // MARK: Turkish
        "tr": """
        cal=toplantı|!toplantım|toplantılar|!toplantılarım|toplantıları|toplantısı|etkinlik|etkinlikler|etkinliğim|!etkinliklerim|takvim|!takvimim|!takvimimde|takvimde|takvimime|randevu|!randevum|randevular|!randevularım|program|!programım|!programımda|programda|planlanan|planlandı|!planım|!planlarım|planlı|müsait|müsait miyim|boş|boş muyum|meşgul|meşgul müyüm|ajanda|!ajandam|!ajandamda|özgür müyüm|özgür müyim|planlanıyor|planlanmış|!planlamam|randevuları|!randevularımı|!takvimimi|!programımı|etkinliklerini|etkinlikleri
        rem=anımsatıcı|anımsatıcılar|anımsatıcım|!anımsatıcılarım|!anımsatıcılarımı|hatırlatıcı|hatırlatıcılar|hatırlatıcım|!hatırlatıcılarım|hatırlatma|!hatırlatmalarım|görev|!görevler|görevim|!görevlerim|!yapılacak|yapılacaklar|!yapılacaklar listem|!yapılacaklar listemde|yapılacaklar listesi|!yapmam gereken|!yapmam gerekenler|alışveriş listesi|son tarihi|son tarih|süresi doluyor|teslim|vadesi dolan|!hatırlatmam|!hatırlatmalarımı|!hatırlatmalar|!ödenecek
        late=gecikmiş|geciken|gecikenler|geciken var|süresi geçmiş|süresi geçen|vadesi geçmiş|vadesi geçen|geç kalmış|geç kalan|gecikti
        sleep=!uyudum|uyku|!uykum|uyumak|!uyumuşum|!uyudum mu|!uykumu; move=adım|adımlar|!adımım|!yürüdüm|yürüyüş|aktif|!aktiftim|aktivite|hareketli|!attım|!aktifdim|!yürüdüğüm|!adım sayım|adım sayısı|!yürüdüm|!yürümüşüm
        heart=nabız|!nabzım|!nabzım kaç|!kalp atış hızım|kalp atış hızı|!dinlenme nabzım|!kalp ritmim|kalp atışı|kalp atış hızım|dinlenme kalp atış hızı; weight=!kilom|!ağırlığım|!kiloyum|kilo|!kilo ağırlığındayım|!ağırlığındayım|!kaç kiloyum|!tartıyorum; gym=antrenman|antrenmanlar|!antrenmanlarım|!antrenmanım|egzersiz|egzersizler|!egzersizlerim|!antrenman yaptım|!spor yaptım|egzersizleri|antrenmanları|!antrenmanlarımı|spor|egzersiz yaptım
        myday=günüm; myweek=haftam
        on=ne var|neler var|neyim var|nelerim var|bir şey var mı|bir şeyim var mı|ne yapacağım|beni ne bekliyor|neler oluyor|var mı|var|başka ne var|başka neler var|daha ne var
        mine=ben|benim|bana|bende|beni|miyim|muyum|müyüm|mıyım|yaptım|ettim|kaldım
        ask=ne|neler|ne zaman|kim|nerede|nasıl|neden|niçin|hangi|kaç|ne kadar|kaç saat|nedir
        make=yaz|yazar|açıkla|çevir|özetle|şiir|hikaye|hikâye|öykü|fıkra|şaka|tarif|tarifi|e posta|eposta|mail|mektup|kod|fikirler|fikir|ipuçları|öner|önerir|yardım|çocuk|çocuğun|başlayanlar|daha iyi|yetişkin|yetişkinin|fil|kilo ver*|zayıfla*
        count=bir|iki|üç|dört|beş|altı|yedi|sekiz|dokuz|on|on bir|on iki
        h12=da|de|te|ta
        coming=gelecek|önümüzdeki
        how=nasıl
        done=anımsatıcı … eklendi|anımsatıcı … kuruldu|hatırlatıcı … eklendi|etkinlik … eklendi
        fill=mı|mi|mu|mü|bir|şey|için|ve|ile|da|de|bu|o|var|yok|neydi|iyi|saat|göster|listele|liste|olan|oldu|geçen|hiç|herhangi|nasıldı|görünüyor|atmışım|yapmam|gerekiyor|gereken|başka|daha|diğer|anlat|söyle|göstersene
        today=bugün|bugünkü|bu sabah|bugün için; tonight=bu akşam|bu gece; tomorrow=yarın|yarınki|yarın için; after=öbür gün|yarından sonra; week=hafta|bu hafta|haftaki|bu haftaki|haftasonu|hafta sonu|bu hafta sonu|bu haftanın; next=gelecek hafta|önümüzdeki hafta|haftaya|gelecek haftaki|gelecek haftanın|önümüzdeki haftanın|önümüzdeki haftaki
        past=dün|dün gece|geçen gece|dün akşam|geçen hafta
        sun=pazar|pazar günü|!pazarları; mon=pazartesi|pazartesi günü|!pazartesileri; tue=salı|salı günü|!salıları; wed=çarşamba|çarşamba günü|!çarşambaları; thu=perşembe|perşembe günü|!perşembeleri; fri=cuma|cuma günü|!cumaları; sat=cumartesi|cumartesi günü|!cumartesileri
        at=saat|saat tam; h24=; am=sabah|sabahleyin|öğleden önce; pm=öğleden sonra; evening=akşam|akşamüstü; midday=öğlen; night=gece
        name=öğle yemeği|akşam yemeği|sabah kahvaltısı; unsure=gece yarısı|buçuk|buçukta|çeyrek|daha sonra|sonra görüşürüz|gelecek ay|birde|ikide|üçte|dörtte|beşte|altıda|yedide|sekizde|dokuzda|onda
        every=her; daily=her gün|günlük; workday=hafta içi|hafta içi her gün|iş günleri
        in=; later=sonra|içinde|da|de|te|ta|için; min=dakika|dk; hr=saat; dy=gün; wk=hafta; one=bir; half=yarım saat sonra|yarım saat içinde; pre=
        remind=bana şunu anımsat {}|bana şunu hatırlat {}|şunu anımsat {}|şunu hatırlat {}|bana {} hatırlat|bana {} anımsat|{} bana hatırlat|{} bana anımsat|{} hatırlat|{} anımsat|{} için anımsatıcı ekle|{} için hatırlatıcı ekle|yeni anımsatıcı {}|anımsatıcı ekle {}
        event={} için takvimime {} ekle|takvimime {} ekle|takvime {} ekle|{} takvimime ekle|{} takvime ekle|{} takvimime {} ekle|yeni etkinlik {}
        tick={} anımsatıcısını tamamla|{} hatırlatıcısını tamamla|{} tamamlandı olarak işaretle|{} yapıldı olarak işaretle|{} bitti olarak işaretle
        cueRemind=hatırlat|anımsat|hatırlatır mısın|anımsatır mısın|hatırlatıcı ekle|anımsatıcı ekle|yeni anımsatıcı; cueEvent=ekle|ekler misin|yeni etkinlik; cueTick=tamamlandı olarak|yapıldı olarak|bitti olarak|tamamlanmış olarak|yapılmış olarak
        glue=şunu|bunu; no=eğer|ama|yoksa|yerine|hariç; please=lütfen
        claim=ekledim|oluşturdum|ayarladım|kurdum|kaydettim|işaretledim|tamamladım|!hatırlatacağım|!anımsatacağım
        """
    ]
}
