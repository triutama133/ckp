import subprocess,sys
import os
SP=os.environ['PGSOCK']
REPO=os.environ['REPO']
PSQL=os.environ['PGBIN']+'/psql'
A='11111111-1111-1111-1111-111111111111'  # alice, owner
B='22222222-2222-2222-2222-222222222222'  # bob, member
E='33333333-3333-3333-3333-333333333333'  # eve, outsider
def run(sql,user=None):
    pre=''
    if user: pre="set role authenticated; select set_config('request.jwt.claim.sub','%s',false);\n"%user
    r=subprocess.run([PSQL,'-h',SP,'-p','54329','-U','postgres','-v','ON_ERROR_STOP=1','-qAt','-c',pre+sql],capture_output=True,text=True)
    return r.returncode, (r.stdout+r.stderr).strip()
fails=0
def check(name,ok,detail=''):
    global fails
    print(('PASS  ' if ok else 'FAIL  ')+name+('' if ok else '   -> '+detail))
    if not ok: fails+=1
def expect_ok(name,sql,user=None,contains=None):
    rc,out=run(sql,user)
    check(name, rc==0 and (contains is None or contains in out), out[-200:])
def expect_err(name,sql,user=None,contains=None):
    rc,out=run(sql,user)
    check(name, rc!=0 and (contains is None or contains in out), out[-200:])
def expect_rows(name,sql,n,user=None):
    rc,out=run(sql,user)
    lines=[l for l in out.split('\n') if l and not l.startswith('set_config') and l!='SET' and not l.startswith('SET')]
    # first non-empty result after set_config echo: the set_config returns the uuid line; drop it
    check(name, rc==0 and str(n)==lines[-1], out[-200:])

# seed (as superuser)
run("""truncate groups, group_members, user_keys, group_key_envelopes, messages, transactions, notifications;
insert into groups values ('g1','Keluarga','%s',null),('g2','Other','%s',null);
insert into group_members values ('m1','g1','%s','owner','accepted',null),('m2','g1','%s','member','accepted',null),('m3','g2','%s','owner','accepted',null);
update groups set encrypted=false, key_version=0;"""%(A,E,A,B,E))

print('--- public keys')
expect_ok('alice publishes her key',"insert into user_keys(user_id,public_key) values ('%s','pubA')"%A,A)
expect_err('bob cannot publish a key in alice\'s name',"insert into user_keys(user_id,public_key) values ('%s','evil')"%A,B)
expect_ok('bob publishes his own',"insert into user_keys(user_id,public_key) values ('%s','pubB')"%B,B)
expect_rows('bob (same group) can read alice\'s key',"select count(*) from user_keys where user_id='%s'"%A,1,B)
expect_rows('eve (no shared group) cannot read alice\'s key',"select count(*) from user_keys where user_id='%s'"%A,0,E)
expect_ok('alice can replace her own key',"update user_keys set public_key='pubA2' where user_id='%s'"%A,A)
rc,out=run("update user_keys set public_key='hijack' where user_id='%s'; select public_key from user_keys where user_id='%s'"%(A,A),B)
check('bob cannot overwrite alice\'s key', 'hijack' not in out, out)

print('--- envelopes')
env=lambda gid,uid,ver,sender:"insert into group_key_envelopes(group_id,user_id,key_version,wrapped_key,sender_user_id,sender_public_key,recipient_public_key) values ('%s','%s',%d,'w','%s','pubA','pubB')"%(gid,uid,ver,sender)
expect_ok('alice (member) hands bob the group key',env('g1',B,1,A),A)
expect_err('eve (not a member) cannot hand out a key for g1',env('g1',E,1,E),E)
expect_err('bob cannot send an envelope pretending to be alice',env('g1',B,2,A),B)
expect_ok('a member can send in their own name',env('g1',A,1,B),B)
expect_rows('bob reads his own envelope',"select count(*) from group_key_envelopes where user_id='%s'"%B,1,B)
expect_rows('eve reads no envelopes of g1',"select count(*) from group_key_envelopes where group_id='g1'",0,E)
expect_err('eve cannot overwrite an existing envelope',"insert into group_key_envelopes(group_id,user_id,key_version,wrapped_key,sender_user_id,sender_public_key,recipient_public_key) values ('g1','%s',1,'x','%s','e','e') on conflict (group_id,user_id,key_version) do update set wrapped_key='x'"%(B,E),E)

print('--- readable rows refused for an encrypted group')
run("update groups set encrypted=true,key_version=1 where id='g1'")
expect_err('plaintext message into encrypted group is refused',"insert into messages(id,group_id,user_id,text,is_system,created_at) values ('m_plain','g1','%s','rahasia',false,now())"%A,A,'encrypted')
expect_err('plaintext transaction into encrypted group is refused',"insert into transactions(id,group_id,user_id,name) values ('t1','g1','%s','makan')"%A,A,'encrypted')
expect_ok('sealed message is accepted',"insert into messages(id,group_id,user_id,text,is_system,created_at,enc,key_version) values ('m_enc','g1','%s','',false,now(),'v1.abc',1)"%A,A)
expect_ok('sealed transaction is accepted',"insert into transactions(id,group_id,user_id,name,enc,key_version) values ('t2','g1','%s','','v1.x',1)"%A,A)
expect_ok('plaintext into a different, unencrypted group still works',"insert into transactions(id,group_id,user_id,name) values ('t3','g2','%s','ok')"%E,E)
expect_ok('personal rows (no group) still work',"insert into transactions(id,group_id,user_id,name) values ('t4',null,'%s','pribadi')"%A,A)
expect_err('an UPDATE that strips the seal is refused too',"update transactions set enc=null where id='t2'",A,'encrypted')

print('--- notifications')
rc,out=run("select body from notifications where id like 'notif_chat_m_enc_%'")
check('sealed message notification carries no text',rc==0 and 'Pesan baru' in out and 'v1.' not in out,out)
run("insert into messages(id,group_id,user_id,text,is_system,created_at) values ('m_open','g2','%s','halo semua',false,now())"%E)
run("insert into group_members values ('m4','g2','%s','member','accepted',null)"%B)
run("insert into messages(id,group_id,user_id,text,is_system,created_at) values ('m_open2','g2','%s','halo dua',false,now())"%E)
rc,out=run("select body from notifications where id like 'notif_chat_m_open2_%'")
check('plain message in an unencrypted group still notifies with its text',rc==0 and 'halo dua' in out,out)


print('--- group flag guards')
run("update groups set encrypted=false,key_version=0 where id='g1'; update group_members set role='admin' where id='m2'")
expect_err('an admin who is not the owner cannot switch encryption on',"update groups set encrypted=true,key_version=1 where id='g1'",B,'owner')
expect_ok('the owner switches it on',"update groups set encrypted=true,key_version=1 where id='g1'",A)
expect_err('nobody can switch it back off (owner)',"update groups set encrypted=false where id='g1'",A,'switched off')
expect_err('nobody can switch it back off (admin)',"update groups set encrypted=false where id='g1'",B,'switched off')
expect_ok('the key version can go up',"update groups set key_version=2 where id='g1'",B)
expect_err('the key version cannot go back',"update groups set key_version=1 where id='g1'",A,'cannot go back')
expect_ok('the SQL editor (no signed-in user) is not restricted',"update groups set encrypted=false,key_version=0 where id='g1'")
expect_ok('other group edits (rename) still work',"update groups set name='Keluarga Besar' where id='g1'",A)

print('--- migration is re-runnable')
rc,out=subprocess.run([PSQL,'-h',SP,'-p','54329','-U','postgres','-v','ON_ERROR_STOP=1','-qAt','-f',REPO+'/supabase/migrations/20261212000000_e2ee.sql','-f',REPO+'/supabase/migrations/20261212010000_e2ee_guards.sql'],capture_output=True,text=True),None
check('running both migrations a second time succeeds',rc.returncode==0,rc.stderr[-200:])
print('\nFAILED: %d'%fails)
sys.exit(1 if fails else 0)
