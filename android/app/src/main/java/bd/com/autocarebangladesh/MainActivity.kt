package bd.com.autocarebangladesh

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

private val Navy = Color(0xFF102A43)
private val Blue = Color(0xFF1479C9)
private val Pale = Color(0xFFF3F7FB)

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { AutoCareApp() }
    }
}

private data class NavItem(val label: String, val icon: ImageVector)

@Composable
private fun AutoCareApp() {
    val tabs = listOf(
        NavItem("হোম", Icons.Default.Home),
        NavItem("ক্যাটাগরি", Icons.Default.Category),
        NavItem("সার্ভিস", Icons.Default.Build),
        NavItem("অ্যাকাউন্ট", Icons.Default.Person)
    )
    var selected by remember { mutableIntStateOf(0) }
    var notice by remember { mutableStateOf<String?>(null) }

    MaterialTheme(
        colorScheme = lightColorScheme(primary = Blue, secondary = Navy, background = Pale)
    ) {
        Scaffold(
            containerColor = Pale,
            bottomBar = {
                NavigationBar(containerColor = Color.White) {
                    tabs.forEachIndexed { index, item ->
                        NavigationBarItem(
                            selected = selected == index,
                            onClick = { selected = index },
                            icon = { Icon(item.icon, contentDescription = item.label) },
                            label = { Text(item.label) }
                        )
                    }
                }
            }
        ) { padding ->
            Column(Modifier.fillMaxSize().padding(padding)) {
                when (selected) {
                    0 -> HomeScreen(onAction = { notice = it })
                    1 -> CategoryScreen(onAction = { notice = it })
                    2 -> ServiceScreen(onAction = { notice = it })
                    else -> AccountScreen(onAction = { notice = it })
                }
            }
            notice?.let { message ->
                AlertDialog(
                    onDismissRequest = { notice = null },
                    confirmButton = { TextButton(onClick = { notice = null }) { Text("ঠিক আছে") } },
                    title = { Text("AutoCare Bangladesh") },
                    text = { Text(message) }
                )
            }
        }
    }
}

@Composable
private fun Header() {
    Row(
        Modifier.fillMaxWidth().background(Navy).padding(horizontal = 20.dp, vertical = 18.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(Icons.Default.DirectionsCar, null, tint = Color.White, modifier = Modifier.size(34.dp))
        Spacer(Modifier.width(10.dp))
        Column {
            Text("AutoCare Bangladesh", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 19.sp)
            Text("আপনার গাড়ির যত্ন, এক জায়গায়", color = Color(0xFFD7E8F7), fontSize = 12.sp)
        }
    }
}

@Composable
private fun HomeScreen(onAction: (String) -> Unit) {
    Header()
    LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        item {
            Column {
                Text("স্বাগতম!", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = Navy)
                Text("যন্ত্রাংশ, পণ্য ও গাড়ির সার্ভিস খুঁজুন", color = Color.DarkGray)
            }
        }
        item {
            Card(colors = CardDefaults.cardColors(containerColor = Blue), shape = RoundedCornerShape(18.dp)) {
                Column(Modifier.fillMaxWidth().padding(20.dp)) {
                    Text("আপনার প্রয়োজনীয় সবকিছু", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                    Text("পার্টস অর্ডার করুন অথবা গ্যারেজ সার্ভিস বুক করুন", color = Color.White)
                    Spacer(Modifier.height(12.dp))
                    Button(onClick = { onAction("পণ্য ক্যাটাগরি থেকে পণ্য বেছে নিন। অর্ডার সুবিধা পরবর্তী ধাপে যুক্ত হবে।") },
                        colors = ButtonDefaults.buttonColors(containerColor = Color.White, contentColor = Blue)) {
                        Text("কেনাকাটা শুরু করুন")
                    }
                }
            }
        }
        item { Text("সেবা ও পণ্যের বিভাগ", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = Navy) }
        item { CategoryGrid(onAction) }
        item {
            Card {
                Row(Modifier.fillMaxWidth().clickable { onAction("গ্যারেজ সার্ভিস বুকিং পরবর্তী ধাপে সংযুক্ত হবে।") }.padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Default.Handyman, null, tint = Blue, modifier = Modifier.size(32.dp))
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text("গ্যারেজ সার্ভিস বুকিং", fontWeight = FontWeight.Bold)
                        Text("মেরামত ও রক্ষণাবেক্ষণ সেবা খুঁজুন", fontSize = 12.sp)
                    }
                    Icon(Icons.Default.ChevronRight, null)
                }
            }
        }
    }
}

@Composable
private fun CategoryGrid(onAction: (String) -> Unit) {
    val items = listOf(
        "মোটরসাইকেল পার্টস" to Icons.Default.TwoWheeler,
        "কার পার্টস" to Icons.Default.DirectionsCar,
        "ইঞ্জিন অয়েল" to Icons.Default.Opacity,
        "টায়ার ও ব্যাটারি" to Icons.Default.TireRepair,
        "কার ওয়াশ" to Icons.Default.LocalCarWash,
        "গাড়ি ক্রয়-বিক্রয়" to Icons.Default.CarRental
    )
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        items.chunked(2).forEach { pair ->
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                pair.forEach { (label, icon) ->
                    Card(Modifier.weight(1f).clickable { onAction("$label বিভাগটি নির্বাচন করেছেন। পণ্য তালিকা ও লাইভ অর্ডার পরবর্তী ধাপে যুক্ত হবে।") }) {
                        Column(Modifier.fillMaxWidth().padding(14.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            Icon(icon, null, tint = Blue, modifier = Modifier.size(30.dp))
                            Spacer(Modifier.height(8.dp))
                            Text(label, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun CategoryScreen(onAction: (String) -> Unit) {
    Header()
    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Text("পণ্য ক্যাটাগরি", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = Navy)
        Spacer(Modifier.height(12.dp))
        CategoryGrid(onAction)
    }
}

@Composable
private fun ServiceScreen(onAction: (String) -> Unit) {
    Header()
    Column(Modifier.fillMaxSize().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("সার্ভিস", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = Navy)
        listOf("গ্যারেজ সার্ভিস", "কার ওয়াশ", "যানবাহন মেরামত", "সার্ভিস বুকিং ট্র্যাক").forEach { service ->
            Card(Modifier.fillMaxWidth().clickable { onAction("$service সুবিধাটি পরবর্তী ধাপে যুক্ত হবে।") }) {
                Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Default.Build, null, tint = Blue)
                    Spacer(Modifier.width(12.dp))
                    Text(service, fontWeight = FontWeight.SemiBold)
                    Spacer(Modifier.weight(1f))
                    Icon(Icons.Default.ChevronRight, null)
                }
            }
        }
    }
}

@Composable
private fun AccountScreen(onAction: (String) -> Unit) {
    Header()
    Column(Modifier.fillMaxSize().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("অ্যাকাউন্ট ও সহযোগী", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = Navy)
        listOf("কাস্টমার", "সেলার / দোকানদার", "গ্যারেজ পার্টনার", "ডেলিভারি পার্টনার", "অর্ডার ও বুকিং ট্র্যাক").forEach { role ->
            OutlinedButton(onClick = { onAction("$role-এর নিবন্ধন ও লগইন ব্যবস্থা ব্যাকএন্ড সংযোগের পর চালু হবে।") },
                modifier = Modifier.fillMaxWidth()) { Text(role) }
        }
    }
}
