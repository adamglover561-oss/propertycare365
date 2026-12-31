/* Fictional test jobs only. Browser-local, not authenticated or cross-device. */
(function(root){
'use strict';
const key='pc360-business-demo-jobs-v1', statuses=['New','Planned','Completed'];
function valid(x){return x&&typeof x.id==='string'&&typeof x.propertyName==='string'&&typeof x.issue==='string'&&statuses.includes(x.status)&&typeof x.propertyType==='string'&&typeof x.fuel==='string';}
function read(){const raw=root.localStorage.getItem(key);if(!raw)return [];const rows=JSON.parse(raw);if(!Array.isArray(rows)||!rows.every(valid))throw Error('Invalid demo data');return rows;}
function write(rows){root.localStorage.setItem(key,JSON.stringify(rows));}
function add(p,issue){const rows=read();if(rows.length>=500)throw Error('Demo job limit reached');const row={id:root.crypto.randomUUID(),propertyName:p.name,propertyType:p.type,fuel:p.fuel||'Unknown',issue,status:'New',createdAt:new Date().toISOString()};if(!valid(row))throw Error('Invalid request');rows.push(row);write(rows);return row;}
function update(id,status){if(!statuses.includes(status))throw Error('Invalid status');const rows=read();const row=rows.find(r=>r.id===id);if(!row)throw Error('Demo request not found');row.status=status;write(rows);return row;}
root.PC360DemoJobs={key,read,add,update};
})(window);
