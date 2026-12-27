/* Connexion de l'École des Prédicateurs à sa base de données (Supabase).
   Laisser vide = mode démonstration (données fictives, rien n'est enregistré).
   Une fois le projet Supabase créé : Project Settings > API, copier « Project URL »
   et la clé publique « anon / publishable ». Cette clé est faite pour être publique :
   ce sont les règles d'accès de la base qui protègent les données. Ne JAMAIS mettre ici
   la clé « service_role » ou « secret ». */
window.ECOLE_CONFIG = {
  supabaseUrl: 'https://oiogiwqjbyfyuxgmqrvm.supabase.co',
  supabaseAnonKey: 'sb_publishable_mjfS9GC3fTWuBq6IiULlvw_l7sO4wV-'
};
