// Test de charge de la VRAIE base (Supabase) : 5 000 utilisateurs connectés en même temps.
// Outil : k6 (https://k6.io), gratuit. À lancer depuis un ordinateur avec une bonne connexion,
// sur une base de TEST ou avant l'ouverture aux utilisateurs (pas pendant une délibération).
//
//   k6 run -e URL=https://xxxx.supabase.co -e CLE=cle_publique \
//          -e EMAIL=test.etudiant@ecole-predicateurs.invalid -e MDP=motdepasse tests/charge-5000.js
//
// Scénario : montée à 5 000 utilisateurs en 2 minutes, 5 minutes à 5 000, puis descente.
// Chaque utilisateur ouvre l'application (etat_ecole), puis la recharge toutes les 10 à 20 secondes.
// Réussi si 95 % des ouvertures prennent moins de 800 ms et moins de 1 % échouent.
import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [
    { duration: '2m', target: 5000 },
    { duration: '5m', target: 5000 },
    { duration: '1m', target: 0 },
  ],
  thresholds: {
    http_req_failed: ['rate<0.01'],
    'http_req_duration{nom:etat_ecole}': ['p(95)<800'],
  },
};

const URL = __ENV.URL, CLE = __ENV.CLE;

export function setup() {
  const r = http.post(`${URL}/auth/v1/token?grant_type=password`, JSON.stringify({ email: __ENV.EMAIL, password: __ENV.MDP }),
    { headers: { apikey: CLE, 'Content-Type': 'application/json' } });
  check(r, { 'connexion du compte de test': x => x.status === 200 });
  return { jeton: r.json('access_token') };
}

export default function (data) {
  const r = http.post(`${URL}/rest/v1/rpc/etat_ecole`, '{}', {
    headers: { apikey: CLE, Authorization: `Bearer ${data.jeton}`, 'Content-Type': 'application/json' },
    tags: { nom: 'etat_ecole' },
  });
  check(r, { 'données reçues': x => x.status === 200 && x.body.length > 100 });
  sleep(10 + Math.random() * 10);
}
