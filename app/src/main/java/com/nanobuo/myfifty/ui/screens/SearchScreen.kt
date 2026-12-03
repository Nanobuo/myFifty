package com.nanobuo.myfifty.ui.screens

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.ArrowDropDown
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.nanobuo.myfifty.domain.ExpenseFilter
import com.nanobuo.myfifty.domain.ExpenseKind
import com.nanobuo.myfifty.domain.Money
import com.nanobuo.myfifty.domain.Offline
import com.nanobuo.myfifty.domain.Search
import com.nanobuo.myfifty.ui.AppViewModel
import com.nanobuo.myfifty.ui.components.EmptyState
import com.nanobuo.myfifty.ui.components.SectionCard
import com.nanobuo.myfifty.ui.components.monthLabel

/** Ricerca su tutti i movimenti, con filtri per periodo, categoria, chi ha pagato e tipo. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SearchScreen(vm: AppViewModel, onOpenExpense: (String) -> Unit, onBack: () -> Unit) {
    val data by vm.data.collectAsStateWithLifecycle()
    val pending by vm.pending.collectAsStateWithLifecycle()
    val d = data ?: return
    var query by rememberSaveable { mutableStateOf("") }
    var categories by rememberSaveable { mutableStateOf(listOf<String>()) }
    var payers by rememberSaveable { mutableStateOf(listOf<String>()) }
    var kinds by rememberSaveable { mutableStateOf(listOf<String>()) }
    var periodIdx by rememberSaveable { mutableStateOf(0) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }

    val filter = ExpenseFilter(
        query = query,
        categories = categories.toSet(),
        payers = payers.toSet(),
        kinds = kinds.map { ExpenseKind.fromKey(it) }.toSet(),
        period = ExpenseFilter.Period.entries[periodIdx],
    )
    val result = remember(d.expenses, filter) {
        Search.run(d.expenses, filter, vm.today(), { d.categoryOf(it).name }, { d.nameOf(it) })
    }
    val pendingIds = remember(pending) { Offline.pendingExpenseIds(pending) }
    val cur = d.household.currency

    Scaffold(
        topBar = {
            TopAppBar(
                navigationIcon = { IconButton(onBack) { Icon(Icons.AutoMirrored.Outlined.ArrowBack, "Indietro") } },
                title = {
                    TextField(
                        value = query, onValueChange = { query = it.take(80) },
                        placeholder = { Text("Cerca movimenti") },
                        leadingIcon = { Icon(Icons.Outlined.Search, null) },
                        trailingIcon = { if (query.isNotEmpty()) IconButton({ query = "" }) { Icon(Icons.Outlined.Close, "Cancella") } },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                        colors = TextFieldDefaults.colors(
                            focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent,
                            focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent,
                        ),
                        modifier = Modifier.fillMaxWidth().focusRequester(focus),
                    )
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
        },
    ) { pad ->
        LazyColumn(
            Modifier.fillMaxSize().padding(pad),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            item {
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SingleFilter(
                        label = ExpenseFilter.Period.entries[periodIdx].label,
                        active = periodIdx != 0,
                        options = ExpenseFilter.Period.entries.map { it.label },
                        selected = periodIdx,
                        onSelect = { periodIdx = it },
                    )
                    MultiFilter(
                        label = "Categoria", active = categories,
                        options = d.categories.map { it.key to it.name },
                        onChange = { categories = it },
                    )
                    MultiFilter(
                        label = "Pagato da", active = payers,
                        options = d.members.map { it.id to it.name },
                        onChange = { payers = it },
                    )
                    MultiFilter(
                        label = "Tipo", active = kinds,
                        options = listOf("expense" to "Spese", "refund" to "Rimborsi", "settlement" to "Saldi"),
                        onChange = { kinds = it },
                    )
                    if (!filter.isEmpty) {
                        TextButton({ query = ""; categories = emptyList(); payers = emptyList(); kinds = emptyList(); periodIdx = 0 }) {
                            Text("Azzera")
                        }
                    }
                }
            }
            if (result.count == 0) {
                item {
                    EmptyState(
                        if (filter.isEmpty) "Nessun movimento" else "Nessun risultato",
                        if (filter.isEmpty) "Non ci sono ancora movimenti in questa casa." else "Prova a cambiare parole o filtri.",
                    )
                }
                return@LazyColumn
            }
            item {
                SectionCard {
                    Text(
                        if (result.count == 1) "1 movimento" else "${result.count} movimenti",
                        style = MaterialTheme.typography.titleMedium,
                    )
                    Row(Modifier.fillMaxWidth()) {
                        Column(Modifier.weight(1f)) {
                            Text("Spese", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text(Money.format(result.expenseCents, cur), style = MaterialTheme.typography.titleMedium)
                        }
                        if (result.refundCents > 0) Column(Modifier.weight(1f)) {
                            Text("Rimborsi", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text(Money.format(result.refundCents, cur), style = MaterialTheme.typography.titleMedium)
                        }
                    }
                }
            }
            result.groups.forEach { g ->
                item(key = "m${g.month}") {
                    Row(Modifier.fillMaxWidth().padding(top = 12.dp, start = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(monthLabel(g.month, long = true), style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                        Text(Money.format(g.netCents, cur), style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                items(g.expenses, key = { it.id }) { e ->
                    ExpenseRow(e, d, vm.myId, pending = e.id in pendingIds, showDate = true) { onOpenExpense(e.id) }
                }
            }
        }
    }
}

@Composable
private fun SingleFilter(label: String, active: Boolean, options: List<String>, selected: Int, onSelect: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        FilterChip(
            selected = active, onClick = { open = true }, label = { Text(label) },
            trailingIcon = { Icon(Icons.Outlined.ArrowDropDown, null, Modifier.size(18.dp)) },
        )
        DropdownMenu(open, { open = false }) {
            options.forEachIndexed { i, o ->
                DropdownMenuItem(
                    text = { Text(o) },
                    trailingIcon = { if (i == selected) Icon(Icons.Outlined.Check, null) },
                    onClick = { onSelect(i); open = false },
                )
            }
        }
    }
}

@Composable
private fun MultiFilter(label: String, active: List<String>, options: List<Pair<String, String>>, onChange: (List<String>) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val text = when (active.size) {
        0 -> label
        1 -> options.firstOrNull { it.first == active[0] }?.second ?: label
        else -> "$label (${active.size})"
    }
    Box {
        FilterChip(
            selected = active.isNotEmpty(), onClick = { open = true }, label = { Text(text) },
            trailingIcon = { Icon(Icons.Outlined.ArrowDropDown, null, Modifier.size(18.dp)) },
        )
        DropdownMenu(open, { open = false }) {
            options.forEach { (key, name) ->
                val checked = key in active
                DropdownMenuItem(
                    text = { Text(name) },
                    leadingIcon = { Checkbox(checked = checked, onCheckedChange = null) },
                    onClick = { onChange(if (checked) active - key else active + key) },
                )
            }
        }
    }
}
