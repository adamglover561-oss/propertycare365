// Staging only: read workbook in an isolated worker; never write customer data.
self.onmessage=e=>{try{
 const bytes=e.data;
 if(!(bytes instanceof ArrayBuffer)||bytes.byteLength>2*1024*1024)throw Error('Choose an Excel file under 2 MB.');
 importScripts('https://cdn.sheetjs.com/xlsx-0.20.3/package/dist/xlsx.full.min.js');
 const wb=XLSX.read(bytes,{type:'array',sheetRows:102,cellFormula:false,cellHTML:false,cellStyles:false});
 const name=wb.SheetNames[0];if(!name)throw Error('The workbook is empty.');
 const sheet=wb.Sheets[name];const ref=sheet['!fullref']||sheet['!ref'];if(!ref)throw Error('The first worksheet is empty.');
 const range=XLSX.utils.decode_range(ref);
 if(range.e.r-range.s.r+1>101||range.e.c-range.s.c+1>100)throw Error('Use a first worksheet with a header and up to 100 property rows and 100 columns.');
 const rows=XLSX.utils.sheet_to_json(sheet,{header:1,raw:false,defval:'',blankrows:false});
 self.postMessage({rows});
}catch(e){self.postMessage({error:'Excel import failed: '+String(e.message||e).slice(0,220)+'. You can save the sheet as CSV instead.'});}finally{self.close();}};