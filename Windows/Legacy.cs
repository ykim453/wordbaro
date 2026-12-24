using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Text.RegularExpressions;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Globalization;
using System.Linq;

namespace WordBaro {
    // 본 제품은 한컴의 HWP 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.
    internal static partial class Legacy {
        // Windows Structured Storage reads compound streams, including mini streams.
        [ComImport,Guid("0000000b-0000-0000-C000-000000000046"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface Storage {
            void CreateStream();
            [PreserveSig] int OpenStream([MarshalAs(UnmanagedType.LPWStr)]string name,IntPtr reserved,int mode,int flags,out IStream stream);
            void CreateStorage();
            [PreserveSig] int OpenStorage([MarshalAs(UnmanagedType.LPWStr)]string name,IntPtr priority,int mode,IntPtr exclude,int flags,out Storage storage);
        }
        [DllImport("ole32.dll",CharSet=CharSet.Unicode)]
        static extern int StgOpenStorage(string path,IntPtr priority,int mode,IntPtr exclude,int flags,out Storage storage);
        static InvalidDataException Broken(){return new InvalidDataException("이 파일은 손상되었거나 지원되지 않는 문서예요.");}
        static InvalidDataException Limit(){return new InvalidDataException("문서가 너무 크거나 복잡해요.");}
        static InvalidDataException Locked(){return new InvalidDataException("보호된 문서는 원본 앱에서 열어 주세요.");}
        static int U(byte[] b,int off){return BitConverter.ToUInt16(b,off);}
        static int I(byte[] b,int off){return BitConverter.ToInt32(b,off);}
        static string Wide(byte[] b,int off,int n){return Encoding.Unicode.GetString(b,off,checked(2*n));}
        static byte[] Get(Storage storage,string name,bool optional=false){
            IStream s;
            if(storage.OpenStream(name,IntPtr.Zero,16,0,out s)!=0){if(optional)return null;throw Broken();}
            try{
                System.Runtime.InteropServices.ComTypes.STATSTG st;s.Stat(out st,1);
                if(st.cbSize<0||st.cbSize>41943040)throw Limit();
                var data=new byte[(int)st.cbSize];
                var ptr=Marshal.AllocHGlobal(4);
                try {s.Read(data,data.Length,ptr);if(Marshal.ReadInt32(ptr)!=data.Length)throw Broken();}
                finally{Marshal.FreeHGlobal(ptr);}
                return data;
            }finally{Marshal.ReleaseComObject(s);}
        }
        public static void Read(string path,Document doc){
            Storage storage;
            if(StgOpenStorage(path,IntPtr.Zero,32,IntPtr.Zero,0,out storage)!=0)throw Broken();
            try {
                switch(Path.GetExtension(path).ToLowerInvariant()){
                    case ".hwp":ReadHwp(storage,doc);break;
                    case ".doc":ReadDoc(storage,doc);break;
                    case ".xls":ReadXls(storage,doc);break;
                    case ".ppt":ReadPpt(storage,doc);break;
                }
            }finally{Marshal.ReleaseComObject(storage);}
        }
        static void ReadHwp(Storage st,Document doc){
            byte[] h=Get(st,"FileHeader");
            if(Encoding.ASCII.GetString(h,0,17)!="HWP Document File"||h[35]!=5)throw Broken();
            int flags=I(h,36);
            if((flags&0x116)!=0)throw Locked();
            Storage body;
            if(st.OpenStorage("BodyText",IntPtr.Zero,16,IntPtr.Zero,0,out body)!=0)throw Broken();
            int budget=24*1024*1024;
            try{
                for(int n=0;n<4096;n++){
                    byte[] b=Get(body,"Section"+n,true);if(b==null)break;
                    if((flags&1)!=0){
                        using(var def=new DeflateStream(new MemoryStream(b),CompressionMode.Decompress))
                        using(var output=new MemoryStream()){
                            var part=new byte[16384];int k;
                            while((k=def.Read(part,0,part.Length))>0){if(output.Length+k>budget)throw Limit();output.Write(part,0,k);}
                            b=output.ToArray();
                        }
                    }
                    budget-=b.Length;if(budget<0)throw Limit();
                    int p=0;
                    while(p+4<=b.Length){
                        int record=I(b,p);p+=4;int length=(int)((uint)record>>20);
                        if(length==4095){length=I(b,p);p+=4;}
                        if(length<0||length>b.Length-p)throw Broken();
                        if((record&1023)==67){
                            StringBuilder s=new StringBuilder();
                            for(int i=p;i+1<p+length;i+=2){
                                int ch=U(b,i);
                                if(ch==9||ch==30||ch==31)s.Append(' ');
                                if(ch==10||ch==13)s.AppendLine();
                                if(ch>=32)s.Append(ch==0xF53A?'한':(char)ch);
                                else if((ch>=1&&ch<=9)||ch==11||ch==12||(ch>=14&&ch<=23))i+=14;
                            }
                            doc.Append(s.ToString());
                        }
                        p+=length;
                    }
                }
            }finally{Marshal.ReleaseComObject(body);}
        }
        static void ReadDoc(Storage storage,Document doc){
            var w=Get(storage,"WordDocument");
            if(U(w,0)!=0xa5ec||U(w,2)<0xc1)throw Broken();
            int flags=U(w,10);
            if((flags&0x8100)!=0)throw Locked();
            var t=Get(storage,(flags&0x200)!=0?"1Table":"0Table");
            int count=I(w,76),p=I(w,418),end=checked(p+I(w,422));
            if(count<0||count>3000000||end>t.Length)throw Limit();
            while(p<end&&t[p]==1)p+=3+U(t,p+1);
            if(p>=end||t[p]!=2)throw Broken();
            int length=I(t,p+1),pieces=(length-4)/12;
            p+=5;
            if(length<4||length>t.Length-p||pieces>300000)throw Broken();
            var body=new StringBuilder();
            for(int i=0;i<pieces;i++){
                int cp=I(t,p+i*4);if(cp>=count)break;
                int chars=Math.Min(count,I(t,p+i*4+4))-cp;
                if(cp<0||chars<0||chars>3000000-body.Length)throw Limit();
                int offset=I(t,p+4*(pieces+1)+i*8+2);
                int start=offset&0x3fffffff;
                body.Append((offset&0x40000000)!=0?Encoding.GetEncoding(1252).GetString(w,start/2,chars):Wide(w,start,chars));
            }
            string txt=Regex.Replace(body.ToString(),"\u0013[^\u0014\u0015]*[\u0014\u0015]","",RegexOptions.None,TimeSpan.FromMilliseconds(800));
            foreach(string line in txt.Split('\r','\n','\u0007','\u000b','\u000c'))doc.Append(Regex.Replace(line,"[\u0000-\u0008\u000e-\u001f]",""));
        }
        sealed class Shared {
            readonly List<byte[]> parts;
            int n=0,p=8;
            public Shared(List<byte[]> parts){this.parts=parts;}
            int Next(){while(p>=parts[n].Length){n++;p=0;}return parts[n][p++];}
            int Short(){return Next()|(Next()<<8);}
            public string Text(){
                int length=Short(),flags=Next(),runs=(flags&8)!=0?Short():0,extra=(flags&4)!=0?Short()|(Short()<<16):0;
                bool wide=(flags&1)!=0;
                var s=new StringBuilder();
                for(int i=0;i<length;i++){
                    if(p==parts[n].Length)wide=(Next()&1)!=0;
                    s.Append((char)(wide?Short():Next()));
                }
                if(extra<0||extra>8000000)throw Limit();
                for(int i=0;i<runs*4+extra;i++)Next();
                return s.ToString();
            }
        }
        static double Rk(int x){
            double v=(x&2)!=0?(double)(x>>2):BitConverter.Int64BitsToDouble((long)(x&~3)<<32);
            return (x&1)!=0?v/100:v;
        }
        static void ReadXls(Storage storage,Document doc){
            var b=Get(storage,"Workbook",true)??Get(storage,"Book");
            if(U(b,0)!=0x809||U(b,4)!=0x600)throw Broken();
            var tabs=new List<KeyValuePair<int,Sheet>>();
            var parts=new List<byte[]>();var formats=new List<int>();var strings=new List<string>();
            bool more=false,date=false;int p=0;
            while(p+4<=b.Length){
                int type=U(b,p),len=U(b,p+2),r=p+4;p=r+len;
                if(p>b.Length)throw Broken();
                if(type==10)break;
                if(type==47)throw Locked();
                if(type==0x85&&b[r+4]==0&&b[r+5]==0){
                    if(tabs.Count>512)throw Limit();
                    int size=b[r+6];string name=(b[r+7]&1)!=0?Wide(b,r+8,size):Encoding.GetEncoding(28591).GetString(b,r+8,size);
                    tabs.Add(new KeyValuePair<int,Sheet>(I(b,r),new Sheet(name)));
                }
                if(type==224)formats.Add(U(b,r+2));
                if(type==34)date=U(b,r)!=0;
                more=type==252||(type==60&&more);
                if(more){if(parts.Count>50000)throw Limit();var a=new byte[len];Array.Copy(b,r,a,0,len);parts.Add(a);}
            }
            if(parts.Count>0){
                var s=new Shared(parts);int n=I(parts[0],4);if(n<0||n>150000)throw Limit();
                for(int i=0;i<n;i++)strings.Add(s.Text());
            }
            Func<double,int,string> fmt=(val,xf)=>Numbers.Format(val.ToString(CultureInfo.InvariantCulture),xf<formats.Count?formats[xf]:0,"",date);
            int budget=500000;
            foreach(var tab in tabs){
                var sheet=tab.Value;doc.Sheets.Add(sheet);
                p=tab.Key;
                while(p+4<=b.Length){
                    if(--budget<0)throw Limit();
                    int type=U(b,p),len=U(b,p+2),r=p+4;p=r+len;
                    if(p>b.Length)throw Broken();
                    if(type==10)break;
                    if(len<6)continue;
                    int row=1+U(b,r),col=U(b,r+2),style=U(b,r+4);
                    switch(type){
                        case 0xfd:sheet.Put(row,col,strings[I(b,r+6)]);break;
                        case 0x203:case 6:if(type!=6||U(b,r+12)!=65535)sheet.Put(row,col,fmt(BitConverter.ToDouble(b,r+6),style));break;
                        case 0x27e:sheet.Put(row,col,fmt(Rk(I(b,r+6)),style));break;
                        case 0xbd:for(int j=4;j+6<=len-2;j+=6)sheet.Put(row,col+(j-4)/6,fmt(Rk(I(b,r+j+2)),U(b,r+j)));break;
                        case 0x205:sheet.Put(row,col,b[r+7]==0?(b[r+6]==0?"FALSE":"TRUE"):"#ERROR");break;
                        case 0x204:int size=U(b,r+6);sheet.Put(row,col,(b[r+8]&1)!=0?Wide(b,r+9,size):Encoding.GetEncoding(28591).GetString(b,r+9,size));break;
                    }
                }
            }
        }
    }
}
