using System;
using System.Collections.Generic;
using System.Linq;
using System.IO;
using System.Reflection;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Microsoft.Win32;

[assembly: AssemblyTitle("워드바로")]
[assembly: AssemblyProduct("워드바로")]
[assembly: AssemblyDescription("PDF · 한글 · Word · Excel · PowerPoint 문서 뷰어")]
[assembly: AssemblyVersion("1.1.0.0")]
[assembly: AssemblyFileVersion("1.1.0.0")]

namespace WordBaro
{
    internal sealed class MainWindow
    {
        internal readonly Window View;
        readonly History history;
        Document doc;
        int pageIndex, columnGroup, zoom=100;
        bool onlyStars,busy;
        readonly Brush ink=ColorOf("#192646"), blue=ColorOf("#3653D7"), muted=ColorOf("#65748D"), gold=ColorOf("#DC8C03");
        internal const string Notice="본 제품은 한컴의 HWP 문서 파일(.hwp) 공개 문서를 참고하여 개발하였습니다.";
        const int PageColumns=80;
        static Brush ColorOf(string value){var brush=(SolidColorBrush)new BrushConverter().ConvertFromString(value);brush.Freeze();return brush;}
        internal T UI<T>(string id) where T:FrameworkElement {return (T)View.FindName(id);}
        Button Btn(string id){return UI<Button>(id);}
        TextBox Box(string id){return UI<TextBox>(id);}
        TextBlock Label(string id){return UI<TextBlock>(id);}
        void Visible(string id,bool flag){UI<FrameworkElement>(id).Visibility=flag?Visibility.Visible:Visibility.Collapsed;}
        void Report(string message, bool error=false){Label("Status").Text=message;Label("Status").Foreground=error?ColorOf("#AC2B46"):muted;Label("Status").ToolTip=message;}
        void Loading(bool flag){busy=flag;Visible("Busy",flag);View.Cursor=flag?Cursors.Wait:null;}
        DataGrid Table{get{return UI<DataGrid>("Table");}}
        ComboBox Sheets{get{return UI<ComboBox>("SheetList");}}
        int PageCount{get{return doc==null?0:doc.Pages!=null?doc.Pages.Count:doc.Slides.Count;}}
        static string HistoryFile(){return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"WordBaro","recent.txt");}
        internal MainWindow(bool test=false)
        {
            using(var xml=Assembly.GetExecutingAssembly().GetManifestResourceStream("Main.xaml"))
                View=(Window)XamlReader.Load(xml);
            history=new History(test?null:HistoryFile());
            View.MaxHeight=SystemParameters.WorkArea.Height;
            View.Height=Math.Min(View.Height,Math.Max(560,View.MaxHeight-35));
            View.Width=Math.Min(View.Width,Math.Max(736,SystemParameters.WorkArea.Width-24));
            View.StateChanged+=(o,e)=>{View.MaxHeight=View.WindowState==WindowState.Maximized?Double.PositiveInfinity:SystemParameters.WorkArea.Height;};
            Btn("Pick").Click+=(o,e)=>Pick();
            Btn("Open").Click+=(o,e)=>Pick();
            Btn("Home").Click+=(o,e)=>Home();
            Btn("Back").Click+=(o,e)=>Home();
            Btn("Recent").Click+=(o,e)=>{onlyStars=false;Refresh();};
            Btn("Stars").Click+=(o,e)=>{onlyStars=true;Refresh();};
            Btn("Star").Click+=(o,e)=>{if(doc!=null)Star(history.Find(doc.FilePath));};
            Btn("Help").Click+=(o,e)=>Help();
            Btn("Sample").Click+=async(o,e)=>await Open(null);
            UI<Border>("Hero").MouseLeftButtonUp+=(o,e)=>{if(!e.Handled)Pick();};
            Box("Filter").TextChanged+=(o,e)=>Refresh();
            View.PreviewKeyDown+=OnKey;
            View.PreviewDragOver+=(o,e)=>{ e.Effects=!busy&&e.Data.GetDataPresent(DataFormats.FileDrop)?DragDropEffects.Copy:DragDropEffects.None;e.Handled=true; };
            View.PreviewDragEnter+=(o,e)=>{ e.Effects=!busy&&e.Data.GetDataPresent(DataFormats.FileDrop)?DragDropEffects.Copy:DragDropEffects.None;e.Handled=true; };
            View.PreviewDrop+=async(o,e)=>{
                e.Handled=true;
                if(busy||!e.Data.GetDataPresent(DataFormats.FileDrop))return;
                string[] paths=e.Data.GetData(DataFormats.FileDrop) as string[];
                if(paths!=null&&paths.Length==1)await Open(paths[0]);else Report("문서를 한 번에 하나씩 놓아 주세요.",true);
            };
            Btn("Next").Click+=async(o,e)=>await Turn(pageIndex+1);
            Btn("Prev").Click+=async(o,e)=>await Turn(pageIndex-1);
            Box("Page").KeyDown+=async(o,e)=>{
                if(e.Key!=Key.Enter)return;
                e.Handled=true;
                int n;
                if(!Int32.TryParse(Box("Page").Text,out n)||n<1||n>PageCount){
                    Box("Page").Text=(pageIndex+1).ToString();Report("전체 쪽 수 범위 안에서 입력해 주세요.",true);return;
                }
                await Turn(n-1);
            };
            Btn("SearchButton").Click+=(o,e)=>FindNext();
            Box("Find").KeyDown+=(o,e)=>{if(e.Key==Key.Enter){e.Handled=true;FindNext();}};
            Btn("Larger").Click+=(o,e)=>ChangeZoom(zoom+10);
            Btn("Smaller").Click+=(o,e)=>ChangeZoom(zoom-10);
            Btn("Scale").Click+=(o,e)=>ChangeZoom(100);
            View.PreviewMouseWheel+=(o,e)=>{if(doc!=null&&Keyboard.Modifiers==ModifierKeys.Control){e.Handled=true;ChangeZoom(zoom+(e.Delta>0?10:-10));}};
            View.SizeChanged+=(o,e)=>{if(doc!=null&&doc.Pages!=null)ChangeZoom(zoom);};
            Sheets.SelectionChanged+=(o,e)=>{columnGroup=0;ShowSheet();};
            Btn("LeftCols").Click+=(o,e)=>{if(columnGroup>0)columnGroup--;ShowSheet();};
            Btn("RightCols").Click+=(o,e)=>{columnGroup++;ShowSheet();};
            Table.CurrentCellChanged+=(o,e)=>{
                var cell=Table.CurrentCell;
                var row=cell.Item as GridRow;
                if(row==null||cell.Column==null||cell.Column.DisplayIndex<1)return;
                int col=columnGroup*PageColumns+cell.Column.DisplayIndex-1;
                Box("Cell").Text=Sheet.Label(col)+row.Number+"     "+row.Values[col];
                Box("Cell").ToolTip=Box("Cell").Text;
            };
            View.Closed+=(o,e)=>{if(doc!=null&&!busy)doc.Dispose();};
            Home();
        }

        async void Pick()
        {
            if(busy)return;
            var picker=new OpenFileDialog{
                Title="워드바로에서 문서 열기",CheckFileExists=true,Multiselect=false,
                Filter="지원하는 문서|"+String.Join(";",Document.Types.Select(ext=>"*."+ext))
                    +"|PDF|*.pdf|한글|*.hwp;*.hwpx|Word|*.doc;*.docx|Excel|*.xls;*.xlsx|PowerPoint|*.ppt;*.pptx"
            };
            if(picker.ShowDialog(View)==true)await Open(picker.FileName);
        }
        void Help()
        {
            MessageBox.Show(View,
                "문서를 끌어다 놓거나 Ctrl+O로 열어 보세요. 파일 탐색기의 ‘연결 프로그램’에서 이 실행 파일을 선택할 수도 있어요.\n\n"+
                "PDF와 PowerPoint는 Page Up과 Page Down으로 페이지를 옮깁니다. 한글과 Word 본문은 Ctrl+F로 찾고, Excel은 시트를 고른 뒤 셀을 클릭해 값을 확인하세요. Ctrl과 마우스 휠로 확대하거나 축소할 수 있어요.\n\n"+
                "PowerPoint는 슬라이드별로 글을 읽을 수 있어요. PPTX는 일부 사진도 표시합니다. 원본 배치와 애니메이션은 지원하지 않아요.\n\n"+
                "PDF 100MB, 다른 문서 40MB까지 읽을 수 있어요. 보호된 문서와 매우 큰 표는 지원하지 않아요. 이미지와 서식 일부가 생략되고 수식은 다시 계산하지 않아요.\n\n"+
                "최근 목록에는 이 PC의 파일 경로와 별표만 기록됩니다. 목록에서 지워도 원본은 유지돼요.\n\n"+Notice,
                "워드바로 1.1  ·  사용 안내",MessageBoxButton.OK,MessageBoxImage.Information);
        }
        async void OnKey(object sender,KeyEventArgs e)
        {
            if(busy)return;
            bool ctrl=(Keyboard.Modifiers&ModifierKeys.Control)!=0;
            if(ctrl&&e.Key==Key.O){e.Handled=true;Pick();}
            else if(e.Key==Key.Escape){e.Handled=true;Home();}
            else if(e.Key==Key.F1){e.Handled=true;Help();}
            else if(ctrl&&e.Key==Key.F){
                TextBox input=doc==null?Box("Filter"):doc.Text!=null?Box("Find"):null;
                if(input!=null){e.Handled=true;input.Focus();input.SelectAll();}
            }
            else if(PageCount>0&&(e.Key==Key.PageUp||e.Key==Key.PageDown)){
                e.Handled=true;await Turn(pageIndex+(e.Key==Key.PageUp?-1:1));
            }else if(doc!=null&&doc.Text!=null&&e.Key==Key.F3){e.Handled=true;FindNext();}
        }
        void Reset()
        {
            if(doc!=null) doc.Dispose();
            doc=null;
            Sheets.ItemsSource=null; Table.ItemsSource=null;Table.Columns.Clear();
            Box("TextContent").Clear();Box("Find").Clear();Box("Page").Clear();Box("Cell").Clear();
            UI<Image>("Paper").Source=null;
            Box("SlideTitle").Clear();Box("SlideBody").Clear();
            UI<StackPanel>("SlidePictures").Children.Clear();
            pageIndex=columnGroup=0;zoom=100;
        }
        internal void Home()
        {
            if(busy)return;
            Reset();
            View.Title="워드바로";Label("Title").Text="";Label("Title").ToolTip=null;
            Visible("Reader",false);Visible("Welcome",true);Visible("Star",false);
            Box("Filter").Clear();Refresh();
            Report("파일을 기기에서만 읽어요.    •    Ctrl+O 열기     Ctrl+F 찾기     F1 도움말");
        }
        void Refresh()
        {
            Btn("Stars").Foreground=onlyStars?blue:muted;
            Btn("Recent").Foreground=onlyStars?muted:blue;
            string q=Box("Filter").Text.Trim();
            Visible("Hint",Box("Filter").Text.Length==0);
            var rows=UI<StackPanel>("Entries");
            rows.Children.Clear();
            foreach(var item in history.Items){
                if((onlyStars&&!item.Star)||item.Name.IndexOf(q,StringComparison.OrdinalIgnoreCase)<0)continue;
                var row=new DockPanel{Margin=new Thickness(7,3,7,3)};
                var remove=new Button{ToolTip="목록에서만 지우기",Content="\uE894",Style=(Style)View.FindResource("Symbol"),VerticalAlignment=VerticalAlignment.Center,Foreground=muted};
                remove.Click+=(o,e)=>{history.Items.Remove(item);TrySave();Refresh();Report("목록에서 지웠어요. 원본은 그대로입니다.");};
                DockPanel.SetDock(remove,Dock.Right);row.Children.Add(remove);
                var star=new Button{Content=item.Star?"\uE735":"\uE734",Style=(Style)View.FindResource("Symbol"),ToolTip=item.Star?"즐겨찾기 해제":"즐겨찾기 추가",Foreground=item.Star?gold:muted,VerticalAlignment=VerticalAlignment.Center};
                star.Click+=(o,e)=>Star(item);
                DockPanel.SetDock(star,Dock.Right);row.Children.Add(star);
                var line=new DockPanel();
                var hue=item.Kind=="PDF"?ColorOf("#C23049"):item.Kind.StartsWith("H")?ColorOf("#087D9F"):item.Kind.StartsWith("X")?ColorOf("#177857"):item.Kind.StartsWith("PPT")?ColorOf("#B44924"):blue;
                var badge=new Border{CornerRadius=new CornerRadius(8),Padding=new Thickness(3,11,3,11),Width=62,Background=ColorOf("#F1F5FC"),Margin=new Thickness(0,0,15,0),
                    Child=new TextBlock{Text=item.Kind,TextAlignment=TextAlignment.Center,FontWeight=FontWeights.Bold,FontSize=12,Foreground=hue}};
                DockPanel.SetDock(badge,Dock.Left);line.Children.Add(badge);
                var title=new StackPanel();
                title.Children.Add(new TextBlock{Text=item.Name,FontSize=15,FontWeight=FontWeights.SemiBold,Foreground=ink,TextTrimming=TextTrimming.CharacterEllipsis});
                title.Children.Add(new TextBlock{Text=item.Place,FontSize=12,Margin=new Thickness(0,4,0,0),Foreground=muted,FontWeight=FontWeights.Normal,TextTrimming=TextTrimming.CharacterEllipsis});
                line.Children.Add(title);
                var launch=new Button{Content=line,ToolTip=item.Path,HorizontalContentAlignment=HorizontalAlignment.Stretch,Padding=new Thickness(8,6,8,6)};
                launch.Click+=async(o,e)=>await Open(item.Path);
                row.Children.Add(launch);rows.Children.Add(row);
            }
            Visible("Empty",rows.Children.Count==0);
            Label("EmptyTitle").Text=q!=""?"일치하는 문서가 없어요":onlyStars?"즐겨찾는 문서가 없어요":"최근에 연 문서가 없어요";
            Label("EmptyNote").Text=q!=""?"다른 이름으로 검색해 보세요.":onlyStars?"파일 옆의 별을 눌러 추가해 보세요.":"파일을 열면 이곳에서 다시 찾을 수 있어요.";
            Visible("Sample",q==""&&!onlyStars);
        }
        void TrySave(){try{history.Save();}catch{Report("이 PC에서 최근 문서 목록을 저장하지 못했어요.",true);}}
        void Star(HistoryItem item){if(item==null)return;item.Star=!item.Star;TrySave();Refresh();SetStar();}
        void SetStar(){
            var i=doc==null?null:history.Find(doc.FilePath);
            Visible("Star",i!=null);
            if(i==null)return;
            Btn("Star").Content=i.Star?"\uE735":"\uE734";Btn("Star").Foreground=i.Star?gold:muted;
            Btn("Star").ToolTip=i.Star?"즐겨찾기 해제":"즐겨찾기 추가";
        }

        internal async Task Open(string file)
        {
            if(busy)return;
            Loading(true);
            Document next=null;
            try{
                if(file!=null)file=Path.GetFullPath(file);
                next=await Task.Run(()=>Document.Open(file));
                BitmapSource first=null;
                if(next.Pages!=null)first=await Task.Run(()=>next.Pages.Render(0,1500));
                Reset();
                doc=next;next=null;
                View.Title=doc.Title+"  —  워드바로";
                Label("Title").Text=doc.Title;Label("Title").ToolTip=file;
                Visible("Welcome",false);Visible("Reader",true);
                bool pdf=doc.Pages!=null,sheet=doc.Sheets.Count!=0,slides=doc.Slides.Count!=0;
                Visible("PdfBar",pdf||slides);Visible("PdfScroll",pdf);
                Visible("SlideScroll",slides);
                Visible("FindBar",doc.Text!=null);Visible("TextPanel",doc.Text!=null);
                Visible("BookBar",sheet);Visible("Table",sheet);
                if(pdf){
                    DisplayPage(first,0);
                }else if(slides){
                    DisplaySlide(0);
                }else if(sheet){
                    Sheets.ItemsSource=doc.Sheets; Sheets.SelectedIndex=0;
                }else{
                    Box("TextContent").Text=doc.Text;
                    Box("TextContent").Select(0,0);Box("TextContent").ScrollToHome();
                    Report("본문 보기    •    Ctrl+F 찾기    •    그림과 표 서식은 생략될 수 있어요.");
                }
                ChangeZoom(100);
                onlyStars=false;
                try{history.Visit(file);}catch{Report("문서를 열었지만 목록에는 저장하지 못했어요.",true);}
                SetStar();
            }catch(Exception e){
                if(next!=null)next.Dispose();
                if(doc==null)Visible("Welcome",true);
                Report(e is FileNotFoundException?"파일을 찾을 수 없어요. 이동한 문서는 다시 선택해 주세요.":
                    e is InvalidDataException?e.Message:
                    e is UnauthorizedAccessException?"파일을 읽을 권한이 없어요.":"문서를 열 수 없어요. 암호, 파일 형식 또는 손상 여부를 확인해 주세요.",true);
            }
            finally{Loading(false);}
        }
        async Task Turn(int number)
        {
            if(busy||number<0||number>=PageCount)return;
            if(doc.Slides.Count>0){DisplaySlide(number);return;}
            Loading(true);
            try{var bitmap=await Task.Run(()=>doc.Pages.Render(number,1500));DisplayPage(bitmap,number);}
            catch{Report("이 페이지를 표시하지 못했어요.",true);}
            finally{Loading(false);}
        }
        void SetPage(int index)
        {
            pageIndex=index;
            Box("Page").Text=(index+1).ToString();
            Label("Pages").Text="/  "+PageCount;
            Btn("Prev").IsEnabled=index>0;
            Btn("Next").IsEnabled=index+1<PageCount;
        }
        void DisplayPage(BitmapSource bitmap,int index)
        {
            SetPage(index);
            UI<Image>("Paper").Source=bitmap;
            UI<ScrollViewer>("PdfScroll").ScrollToHome();
            Report("PDF    •    Page Up / Page Down으로 이동    •    Ctrl + 마우스 휠로 확대 및 축소");
        }
        void DisplaySlide(int index)
        {
            SetPage(index);
            Slide slide=doc.Slides[index];
            Label("SlideNumber").Text="슬라이드 "+(index+1)+" / "+PageCount;
            Visible("SlideTitle",slide.Title.Length>0);
            Box("SlideTitle").Text=slide.Title;
            var pictures=UI<StackPanel>("SlidePictures");
            pictures.Children.Clear();
            foreach(byte[] bytes in slide.Pictures){
                BitmapImage image=Slide.Preview(bytes);
                if(image==null)continue;
                pictures.Children.Add(new Image {Source=image,Stretch=Stretch.Uniform,
                    StretchDirection=StretchDirection.DownOnly,Margin=new Thickness(0,16,0,0)});
            }
            Box("SlideBody").Text=slide.Body;
            if(slide.Body.Length==0&&slide.Title.Length==0&&pictures.Children.Count==0)
                Box("SlideBody").Text="이 슬라이드에 표시할 글이나 그림이 없어요.";
            Visible("SlideBody",Box("SlideBody").Text.Length>0);
            ChangeZoom(zoom);
            UI<ScrollViewer>("SlideScroll").ScrollToHome();
            Report("PowerPoint    •    Page Up / Page Down으로 이동    •    글 위주로 표시하며 원본 배치와 일부 그림은 생략됩니다.");
        }
        void ChangeZoom(int percent)
        {
            if(doc==null)return;
            int high=doc.Pages!=null?300:180;
            zoom=Math.Max(60,Math.Min(high,percent));
            Btn("Scale").Content=zoom+"%";
            Btn("Larger").IsEnabled=zoom<high;Btn("Smaller").IsEnabled=zoom>60;
            if(doc.Pages!=null){
                UI<Image>("Paper").Width=Math.Max(220,Math.Min(720,(View.ActualWidth>0?View.ActualWidth:View.Width)-130))*zoom/100;
            }else if(doc.Slides.Count>0){
                Box("SlideTitle").FontSize=28*zoom/100.0;
                Box("SlideBody").FontSize=18*zoom/100.0;
                foreach(Image img in UI<StackPanel>("SlidePictures").Children)img.MaxHeight=410*zoom/100.0;
            }else if(doc.Sheets.Count>0){
                Table.FontSize=14*zoom/100.0;Table.RowHeight=Math.Max(25,35*zoom/100);
                foreach(var col in Table.Columns)col.Width=new DataGridLength((col.DisplayIndex==0?72:154)*zoom/100);
            }else Box("TextContent").FontSize=17*zoom/100.0;
        }
        void FindNext()
        {
            string q=Box("Find").Text;
            if(q.Length==0){Box("Find").Focus();return;}
            var box=Box("TextContent");
            int pos=box.Text.IndexOf(q,Math.Min(box.Text.Length,box.SelectionStart+box.SelectionLength),StringComparison.OrdinalIgnoreCase);
            if(pos<0)pos=box.Text.IndexOf(q,StringComparison.OrdinalIgnoreCase);
            if(pos<0){Report("일치하는 글이 없어요.",true);return;}
            box.Focus();box.Select(pos,q.Length);
            int line=box.GetLineIndexFromCharacterIndex(pos);
            if(line>=0)box.ScrollToLine(line);
            Report("F3을 누르면 다음 일치 항목으로 이동해요.");
        }
        void ShowSheet()
        {
            Sheet sheet=Sheets.SelectedItem as Sheet;
            if(sheet==null)return;
            Table.ItemsSource=null;Table.Columns.Clear();Box("Cell").Clear();Box("Cell").ToolTip=null;
            int start=columnGroup*PageColumns,end=Math.Min(start+PageColumns,sheet.Columns);
            Visible("LeftCols",sheet.Columns>PageColumns);Visible("RightCols",sheet.Columns>PageColumns);
            Btn("LeftCols").IsEnabled=columnGroup>0;Btn("RightCols").IsEnabled=end<sheet.Columns;
            Table.Columns.Add(new DataGridTextColumn{Header="",Binding=new System.Windows.Data.Binding("Number")});
            for(int col=start;col<end;col++){
                var binding=new System.Windows.Data.Binding("Values["+col+"]");
                binding.Mode=System.Windows.Data.BindingMode.OneWay;
                Table.Columns.Add(new DataGridTextColumn{Header=Sheet.Label(col),Binding=binding});
            }
            Table.FrozenColumnCount=1;
            Table.ItemsSource=sheet.Rows.Select(r=>new GridRow{Number=r.Key,Values=new CellValues(r.Value)}).ToList();
            ChangeZoom(zoom);
            Report(sheet.Count==0?"비어 있는 시트입니다.":"셀 "+sheet.Count.ToString("N0")+"개    •    값이 있는 행만 표시해요. 수식은 다시 계산하지 않아요.");
        }
    }
    public sealed class GridRow
    {
        public int Number{get;set;}
        public CellValues Values{get;set;}
    }
    public sealed class CellValues
    {
        readonly Dictionary<int,string> cells;
        public CellValues(Dictionary<int,string> source){cells=source;}
        public string this[int col]{get{string s;return cells.TryGetValue(col,out s)?s:"";}}
    }
    internal static class Program
    {
        [MTAThread]
        public static void Main(string[] args)
        {
            if(args.Length==1 && args[0]=="--pdf-reader"){Environment.ExitCode=Pdf.Serve();return;}
            var dispatcher=new System.Threading.Thread(()=>Show(args));
            dispatcher.SetApartmentState(System.Threading.ApartmentState.STA);
            dispatcher.Start();dispatcher.Join();
        }
        static void Show(string[] args)
        {
            var app=new Application();
            var view=new MainWindow();
            if(args.Length>0){
                view.UI<Grid>("Welcome").Visibility=Visibility.Collapsed;
                view.View.Loaded+=async(o,e)=>await view.Open(args[0]);
            }
            app.Run(view.View);
        }
    }
}
