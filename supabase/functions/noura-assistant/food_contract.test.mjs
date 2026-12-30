import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

test('Static R3a budget precedes issue and does not prevent receipt lookup',()=>{
  const sql=readFileSync(new URL('../../proposals/m5_food_action_v02.sql',import.meta.url),'utf8');
  assert.doesNotMatch(sql,/insert into noura_m5\.food_pilot/i);
  assert.match(sql,/least\(pilot.ends,clock_timestamp\(\)\+interval '3 minutes'\)/);
  assert.match(sql,/alter table noura_m5.food_pilot enable row level security/);
  let last=-1;
  for(const marker of ['select * into existing','if ticket.closed is true','select * into pilot',
      'set issued=issued+1','issued<preview_cap','insert into noura_m5.food_previews',
      'ticket.expires_at<=clock_timestamp()','public.log_food_entry(']){
    assert.ok(sql.indexOf(marker)>last,marker);
    last=sql.indexOf(marker);
  }
});
