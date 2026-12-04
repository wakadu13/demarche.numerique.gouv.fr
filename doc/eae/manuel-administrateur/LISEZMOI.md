# Manuel de l’administrateur – démarche « Intégration EAE »

Le manuel destiné aux administrateurs de la démarche « Intégration à l’École de l’air et de l’espace » est le fichier [`../manuel-administrateur-eae.pdf`](../manuel-administrateur-eae.pdf). Il renvoie au dossier RGPD (`../dossier-rgpd-eae.pdf`) et au modèle de liste de candidats (`../modele-liste-candidats.csv`).

Ce dossier en contient la source :

- `manuel.html` : le texte du manuel ;
- `manuel.css` : sa mise en page (A4, police Marianne tirée de `app/assets/fonts`) ;
- `images/` : les captures d’écran, prises sur une instance de démonstration aux données fictives.

## Régénérer le PDF après une modification

Il faut [WeasyPrint](https://weasyprint.org) 62 ou plus récent, par exemple dans l’environnement Python que le script d’installation crée pour le serveur PDF local :

```bash
~/.serveur-pdf-demarche/venv/bin/weasyprint --pdf-variant pdf/ua-1 doc/eae/manuel-administrateur/manuel.html doc/eae/manuel-administrateur-eae.pdf
```

La commande se lance depuis la racine du dépôt. Écrivez les espaces insécables de la typographie française (avant « : », « ; », « ? », « ! », à l’intérieur des guillemets « ») directement dans `manuel.html`.

Le manuel décrit la démarche telle que la crée `ProcedureTemplates::EaeIntegration` (`app/lib/procedure_templates/eae_integration.rb`) : modifiez-le quand le générateur change.
